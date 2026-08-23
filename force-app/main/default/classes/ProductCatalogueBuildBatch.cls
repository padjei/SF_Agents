/**
 * Phase 02 - builds the Product catalogue from what the Opportunities say was sold.
 *
 * The plan data lives on the Opportunity (Plan_Name__c, Carrier_Lookup__c, Plan_HIOS__c,
 * Medicare_Plan_ID__c), not on the Enrollment - Production Enrollments carry no plan or carrier
 * field at all. Products therefore flow Opportunity -> Product2 -> OpportunityLineItem -> Enrollment,
 * which is the same direction the live model uses when an Enrollment is created from an Application.
 *
 * Distinct carrier + plan + identifier + year becomes one Product2. Product_Key__c is unique, so a
 * re-run cannot create the same product twice - the database refuses it rather than this class
 * having to check first.
 */
public without sharing class ProductCatalogueBuildBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Integer fromYear;
    private final Integer toYear;

    /** Keys created earlier in this run, so chunks do not fight each other over the same plan. */
    private Set<String> keysSeen = new Set<String>();

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    public ProductCatalogueBuildBatch(String batchId, Integer fromYear, Integer toYear) {
        if (String.isBlank(batchId)) {
            throw new CatalogueException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.fromYear = fromYear;
        this.toYear = toYear;
        this.summary = new UnificationMigrationUtils.Summary('Phase 02 - Product catalogue', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date startDate = Date.newInstance(fromYear, 1, 1);
        Date endDate = Date.newInstance(toYear, 12, 31);
        return Database.getQueryLocator([
            SELECT Id, Plan_Name__c, Plan_HIOS__c, Medicare_Plan_ID__c, Effective_Date__c,
                   Carrier_Lookup__c, Carrier_Lookup__r.Name, Carrier_Lookup__r.Category__c
            FROM Opportunity
            WHERE Plan_Name__c != null
              AND Carrier_Lookup__c != null
              AND Effective_Date__c >= :startDate
              AND Effective_Date__c <= :endDate
            ORDER BY Carrier_Lookup__c, Plan_Name__c
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Opportunity> scope) {
        Map<String, Product2> candidates = new Map<String, Product2>();

        for (Opportunity opp : scope) {
            summary.processed++;

            String family = toFamily(opp.Carrier_Lookup__r.Category__c);
            if (family == null) {
                // Carrier sits on a category that is a carrier name rather than a family - the known
                // Category__c pollution. Cannot resolve a product family, so it is an exception.
                summary.skipped++;
                continue;
            }

            String identifier = String.isNotBlank(opp.Plan_HIOS__c)
                ? opp.Plan_HIOS__c
                : opp.Medicare_Plan_ID__c;
            String year = String.valueOf(opp.Effective_Date__c.year());
            String key = buildKey(opp.Carrier_Lookup__c, opp.Plan_Name__c, identifier, year);

            if (keysSeen.contains(key) || candidates.containsKey(key)) {
                summary.skipped++;
                continue;
            }

            Product2 p = new Product2(
                Name              = opp.Plan_Name__c.abbreviate(255),
                Family            = family,
                IsActive          = true,
                Carrier__c        = opp.Carrier_Lookup__c,
                Plan_Identifier__c = identifier,
                Coverage_Year__c  = year
            );
            UnificationMigrationUtils.stamp(p, batchId, runAt);
            candidates.put(key, p);
        }

        if (candidates.isEmpty()) {
            return;
        }

        // Anything already in the catalogue is left alone. Matched on the product's own attributes
        // rather than Product_Key__c: that field is composed by the Product - Before Save flow on
        // save, so a key written here is overwritten and would never match on the way back.
        Set<Id> carrierIds = new Set<Id>();
        Set<String> years = new Set<String>();
        for (Product2 p : candidates.values()) {
            carrierIds.add(p.Carrier__c);
            years.add(p.Coverage_Year__c);
        }
        for (Product2 existing : [
            SELECT Id, Name, Carrier__c, Plan_Identifier__c, Coverage_Year__c
            FROM Product2
            WHERE Carrier__c IN :carrierIds AND Coverage_Year__c IN :years
        ]) {
            String existingKey = buildKey(existing.Carrier__c, existing.Name,
                                          existing.Plan_Identifier__c, existing.Coverage_Year__c);
            if (candidates.containsKey(existingKey)) {
                candidates.remove(existingKey);
                summary.skipped++;
            }
            keysSeen.add(existingKey);
        }
        if (candidates.isEmpty()) {
            return;
        }

        List<Product2> toInsert = candidates.values();
        Database.SaveResult[] results = Database.insert(toInsert, false);
        UnificationMigrationUtils.tally(results, toInsert, summary);

        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                keysSeen.add(buildKey(toInsert[i].Carrier__c, toInsert[i].Name,
                                      toInsert[i].Plan_Identifier__c, toInsert[i].Coverage_Year__c));
            }
        }

        createPricebookEntries(results, toInsert);
    }

    /**
     * A Product cannot be added to an Opportunity without a standard price, so phase 04 depends on
     * this. Failures here are counted but do not fail the product itself - a missing price is
     * recoverable, a missing product is not.
     */
    private void createPricebookEntries(Database.SaveResult[] results, List<Product2> inserted) {
        Id standardPricebookId = getStandardPricebookId();
        if (standardPricebookId == null) {
            return;
        }
        List<PricebookEntry> entries = new List<PricebookEntry>();
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                entries.add(new PricebookEntry(
                    Pricebook2Id = standardPricebookId,
                    Product2Id   = results[i].getId(),
                    UnitPrice    = 0,
                    IsActive     = true,
                    UseStandardPrice = false
                ));
            }
        }
        if (!entries.isEmpty()) {
            Database.SaveResult[] peResults = Database.insert(entries, false);
            for (Integer i = 0; i < peResults.size(); i++) {
                if (!peResults[i].isSuccess()) {
                    summary.recordError(entries[i].Product2Id, 'Price: ' + peResults[i].getErrors()[0].getMessage());
                }
            }
        }
    }

    private Id getStandardPricebookId() {
        if (Test.isRunningTest()) {
            return Test.getStandardPricebookId();
        }
        List<Pricebook2> books = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];
        return books.isEmpty() ? null : books[0].Id;
    }

    /**
     * Carrier Category carries four carrier names alongside the real categories. Only the three that
     * map to a product family are accepted; anything else returns null and lands in the exception count.
     */
    public static String toFamily(String carrierCategory) {
        if (String.isBlank(carrierCategory)) {
            return null;
        }
        String c = carrierCategory.trim().toLowerCase();
        if (c == 'aca') {
            return 'ACA';
        }
        if (c == 'medicare') {
            return 'Medicare';
        }
        if (c == 'ancillary' || c == 'dental' || c == 'vision') {
            return 'Ancillary';
        }
        return null;
    }

    /**
     * A matching key used only inside these batches, to line an Opportunity up with the product it
     * should point at. Deliberately NOT Product_Key__c - that field is composed by the Product -
     * Before Save flow when the record saves, so anything written to it here is discarded.
     */
    public static String buildKey(Id carrierId, String planName, String identifier, String year) {
        return String.valueOf(carrierId).left(15)
            + '|' + (planName == null ? '' : planName.trim().toLowerCase())
            + '|' + (String.isBlank(identifier) ? '-' : identifier.trim().toLowerCase())
            + '|' + year;
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class CatalogueException extends Exception {}
}
