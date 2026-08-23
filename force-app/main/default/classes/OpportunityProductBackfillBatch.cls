/**
 * Phase 04 - gives each Opportunity the product it actually sold, as an Opportunity Line Item
 * pointed at the catalogue entry phase 02 built, and nominates it as the Primary Opportunity Product.
 *
 * This is the phase that unblocks the rest of the model. Entering Quoted requires an active line,
 * entering Application requires a nominated primary, Coverage Segment reads the line's family, and
 * the ACA/Medicare exclusivity rule counts lines. Production has none of them today.
 *
 * The product key is built by ProductCatalogueBuildBatch so there is one definition of it - a second
 * copy here would drift and silently fail to match its own catalogue.
 *
 * Three DML passes per chunk, deliberately: a line item cannot be inserted until the Opportunity has
 * a price book, and the primary cannot be nominated until the line exists.
 */
public without sharing class OpportunityProductBackfillBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Integer fromYear;
    private final Integer toYear;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    public OpportunityProductBackfillBatch(String batchId, Integer fromYear, Integer toYear) {
        if (String.isBlank(batchId)) {
            throw new BackfillException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.fromYear = fromYear;
        this.toYear = toYear;
        this.summary = new UnificationMigrationUtils.Summary('Phase 04 - Opportunity Products', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date startDate = Date.newInstance(fromYear, 1, 1);
        Date endDate = Date.newInstance(toYear, 12, 31);
        return Database.getQueryLocator([
            SELECT Id, Pricebook2Id, Plan_Name__c, Plan_HIOS__c, Medicare_Plan_ID__c,
                   Effective_Date__c, Carrier_Lookup__c, Carrier_Lookup__r.Category__c,
                   Primary_Opportunity_Product__c
            FROM Opportunity
            WHERE Plan_Name__c != null
              AND Carrier_Lookup__c != null
              AND Effective_Date__c >= :startDate
              AND Effective_Date__c <= :endDate
              AND Id NOT IN (SELECT OpportunityId FROM OpportunityLineItem WHERE Line_Status__c = 'Active')
            ORDER BY Id
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Opportunity> scope) {
        // Resolve every Opportunity to its catalogue key first, so the products can be fetched at once.
        Map<Id, String> keyByOpp = new Map<Id, String>();
        for (Opportunity opp : scope) {
            summary.processed++;
            if (ProductCatalogueBuildBatch.toFamily(opp.Carrier_Lookup__r.Category__c) == null) {
                summary.skipped++;
                continue;
            }
            String identifier = String.isNotBlank(opp.Plan_HIOS__c)
                ? opp.Plan_HIOS__c
                : opp.Medicare_Plan_ID__c;
            keyByOpp.put(opp.Id, ProductCatalogueBuildBatch.buildKey(
                opp.Carrier_Lookup__c, opp.Plan_Name__c, identifier,
                String.valueOf(opp.Effective_Date__c.year())));
        }
        if (keyByOpp.isEmpty()) {
            return;
        }

        // The price book entry, not the product, is what a line item points at. Products are matched
        // on their own attributes rather than Product_Key__c, because that field is composed by the
        // Product - Before Save flow on save and does not hold what a caller writes to it.
        Set<Id> carrierIds = new Set<Id>();
        Set<String> years = new Set<String>();
        for (Opportunity opp : scope) {
            if (keyByOpp.containsKey(opp.Id)) {
                carrierIds.add(opp.Carrier_Lookup__c);
                years.add(String.valueOf(opp.Effective_Date__c.year()));
            }
        }
        Map<String, PricebookEntry> entryByKey = new Map<String, PricebookEntry>();
        for (PricebookEntry pe : [
            SELECT Id, Pricebook2Id, Product2Id, Product2.Name, Product2.Carrier__c,
                   Product2.Plan_Identifier__c, Product2.Coverage_Year__c
            FROM PricebookEntry
            WHERE Product2.Carrier__c IN :carrierIds
              AND Product2.Coverage_Year__c IN :years
              AND IsActive = true
        ]) {
            entryByKey.put(
                ProductCatalogueBuildBatch.buildKey(pe.Product2.Carrier__c, pe.Product2.Name,
                                                    pe.Product2.Plan_Identifier__c,
                                                    pe.Product2.Coverage_Year__c),
                pe);
        }

        // Pass 1 - an Opportunity with no price book cannot take a line item.
        List<Opportunity> needBook = new List<Opportunity>();
        Id defaultBookId = null;
        for (Opportunity opp : scope) {
            if (keyByOpp.containsKey(opp.Id) && opp.Pricebook2Id == null) {
                PricebookEntry pe = entryByKey.get(keyByOpp.get(opp.Id));
                if (pe != null) {
                    defaultBookId = pe.Pricebook2Id;
                    needBook.add(new Opportunity(Id = opp.Id, Pricebook2Id = pe.Pricebook2Id));
                }
            }
        }
        if (!needBook.isEmpty()) {
            Database.update(needBook, false);
        }

        // Pass 2 - the line itself.
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>();
        List<Id> lineOppIds = new List<Id>();
        for (Opportunity opp : scope) {
            String key = keyByOpp.get(opp.Id);
            if (key == null) {
                continue;
            }
            PricebookEntry pe = entryByKey.get(key);
            if (pe == null) {
                // Phase 02 did not produce a catalogue entry for this plan. Reported, not invented.
                summary.recordError(opp.Id, 'No catalogue product for key ' + key);
                continue;
            }
            OpportunityLineItem line = new OpportunityLineItem(
                OpportunityId    = opp.Id,
                PricebookEntryId = pe.Id,
                Quantity         = 1,
                UnitPrice        = 0,
                Line_Status__c   = 'Active'
            );
            UnificationMigrationUtils.stamp(line, batchId, runAt);
            lines.add(line);
            lineOppIds.add(opp.Id);
        }
        if (lines.isEmpty()) {
            return;
        }

        Database.SaveResult[] lineResults = Database.insert(lines, false);

        // Pass 3 - nominate the line just created as the primary product.
        List<Opportunity> toStamp = new List<Opportunity>();
        for (Integer i = 0; i < lineResults.size(); i++) {
            if (!lineResults[i].isSuccess()) {
                summary.recordError(lineOppIds[i], lineResults[i].getErrors()[0].getMessage());
                continue;
            }
            Opportunity opp = new Opportunity(Id = lineOppIds[i]);
            opp.Primary_Opportunity_Product__c = lineResults[i].getId();
            UnificationMigrationUtils.stamp(opp, batchId, runAt);
            toStamp.add(opp);
        }
        if (!toStamp.isEmpty()) {
            Database.SaveResult[] oppResults = Database.update(toStamp, false);
            UnificationMigrationUtils.tally(oppResults, toStamp, summary);
        }
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class BackfillException extends Exception {}
}
