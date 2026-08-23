/**
 * Covers phase 04, the Opportunity Product backfill.
 *
 * Runs the catalogue build first, because phase 04 consumes what phase 02 produces - testing it
 * against a hand-made product would prove the two agree on a key they were never asked to share.
 */
@IsTest
private class OpportunityProductBackfillBatchTest {

    private static final Date EFF = Date.newInstance(2026, 1, 1);

    @TestSetup
    static void seed() {
        insert new Account(Name = 'Backfill Test Household');
    }

    private static Carrier__c makeCarrier(String name, String category) {
        Carrier__c c = new Carrier__c(Name = name, Category__c = category);
        insert c;
        return c;
    }

    private static Opportunity makeOpp(String name, Carrier__c carrier, String planName, String identifier) {
        Account a = [SELECT Id FROM Account LIMIT 1];
        return new Opportunity(
            Name                    = name,
            AccountId               = a.Id,
            StageName               = 'Needs Analysis',
            CloseDate               = EFF,
            Type                    = 'ACA',
            Opportunity_Sub_Type__c = 'ACA',
            Carrier_Lookup__c       = carrier.Id,
            Plan_Name__c            = planName,
            Medicare_Plan_ID__c     = identifier,
            Effective_Date__c       = EFF
        );
    }

    /**
     * Builds the catalogue synchronously so the backfill has products to find, and asserts it
     * actually produced a priced product - without a price entry phase 04 has nothing to point a
     * line at, and would fail for a reason that has nothing to do with phase 04.
     */
    private static void buildCatalogue(List<Opportunity> opps) {
        ProductCatalogueBuildBatch cat = new ProductCatalogueBuildBatch('T-P4-CAT', 2026, 2026);
        cat.execute(null, [
            SELECT Id, Plan_Name__c, Plan_HIOS__c, Medicare_Plan_ID__c, Effective_Date__c,
                   Carrier_Lookup__c, Carrier_Lookup__r.Name, Carrier_Lookup__r.Category__c
            FROM Opportunity WHERE Id IN :opps
        ]);
        System.assert([SELECT COUNT() FROM Product2 WHERE Migration_Batch_Id__c = 'T-P4-CAT'] > 0,
            'Precondition: the catalogue build must have produced a product');
        System.assert([SELECT COUNT() FROM PricebookEntry WHERE Product2.Migration_Batch_Id__c = 'T-P4-CAT'] > 0,
            'Precondition: the catalogue product must be priced, or no line can point at it');
    }

    @IsTest
    static void createsALineAndNominatesItAsPrimary() {
        Carrier__c aca = makeCarrier('P4 ACA Carrier', 'ACA');
        List<Opportunity> opps = new List<Opportunity>{
            makeOpp('P4 A', aca, 'Silver 70 HMO', 'H4444-001'),
            makeOpp('P4 B', aca, 'Silver 70 HMO', 'H4444-001')
        };
        insert opps;
        buildCatalogue(opps);

        Test.startTest();
        Database.executeBatch(new OpportunityProductBackfillBatch('T-P4-01', 2026, 2026), 50);
        Test.stopTest();

        List<Opportunity> after = [
            SELECT Id, Primary_Opportunity_Product__c, Migration_Batch_Id__c,
                   Active_ACA_Product_Count__c, Coverage_Segment__c
            FROM Opportunity WHERE Id IN :opps
        ];
        for (Opportunity o : after) {
            System.assertNotEquals(null, o.Primary_Opportunity_Product__c,
                'The line just created must be nominated as the primary product');
            System.assertEquals('T-P4-01', o.Migration_Batch_Id__c, 'The run must stamp its batch id');
            System.assertEquals(1, o.Active_ACA_Product_Count__c,
                'The active ACA roll-up must see the new line - this is what unblocks the Quoted gate');
            System.assertEquals('ACA', o.Coverage_Segment__c,
                'Coverage Segment derives from the primary product family');
        }

        List<OpportunityLineItem> lines = [
            SELECT OpportunityId, Line_Status__c, Product_Family__c, Migration_Batch_Id__c
            FROM OpportunityLineItem WHERE OpportunityId IN :opps
        ];
        System.assertEquals(2, lines.size(), 'One active line per Opportunity');
        for (OpportunityLineItem l : lines) {
            System.assertEquals('Active', l.Line_Status__c, 'The line must be active to count');
            System.assertEquals('ACA', l.Product_Family__c,
                'The before-save flow stamps the family from the product');
            System.assertEquals('T-P4-01', l.Migration_Batch_Id__c, 'Lines carry the marker for rollback');
        }
    }

    @IsTest
    static void opportunityThatAlreadyHasAnActiveLineIsSkipped() {
        Carrier__c aca = makeCarrier('P4 Skip Carrier', 'ACA');
        List<Opportunity> opps = new List<Opportunity>{ makeOpp('P4 Skip', aca, 'Bronze 60 EPO', 'H5555-001') };
        insert opps;
        buildCatalogue(opps);

        // First pass gives it a line.
        OpportunityProductBackfillBatch first = new OpportunityProductBackfillBatch('T-P4-02', 2026, 2026);
        first.execute(null, [
            SELECT Id, Pricebook2Id, Plan_Name__c, Plan_HIOS__c, Medicare_Plan_ID__c, Effective_Date__c,
                   Carrier_Lookup__c, Carrier_Lookup__r.Category__c, Primary_Opportunity_Product__c
            FROM Opportunity WHERE Id IN :opps
        ]);
        Integer afterFirst = [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId IN :opps];
        System.assertEquals(1, afterFirst,
            'The first pass should create exactly one line. Errors: ' + first.summary.errorSamples);

        // The query in start() excludes Opportunities that already hold an active line.
        Test.startTest();
        Database.executeBatch(new OpportunityProductBackfillBatch('T-P4-03', 2026, 2026), 50);
        Test.stopTest();

        System.assertEquals(1, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId IN :opps],
            'A re-run must not add a second line to an Opportunity that already has one');
    }

    @IsTest
    static void missingCatalogueEntryIsReportedNotInvented() {
        Carrier__c aca = makeCarrier('P4 Nocat Carrier', 'ACA');
        List<Opportunity> opps = new List<Opportunity>{ makeOpp('P4 Nocat', aca, 'Unbuilt Plan', 'H7777-001') };
        insert opps;
        // Deliberately no catalogue build.

        Test.startTest();
        Database.executeBatch(new OpportunityProductBackfillBatch('T-P4-04', 2026, 2026), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId IN :opps],
            'With no catalogue entry the batch must not fabricate a product');
        Opportunity after = [SELECT Primary_Opportunity_Product__c FROM Opportunity WHERE Id = :opps[0].Id];
        System.assertEquals(null, after.Primary_Opportunity_Product__c,
            'Nothing should be nominated when nothing was created');
    }

    @IsTest
    static void unresolvableCarrierFamilyIsSkipped() {
        Carrier__c odd = makeCarrier('P4 Odd Carrier', 'Other');
        List<Opportunity> opps = new List<Opportunity>{ makeOpp('P4 Odd', odd, 'Odd Plan', 'H8888-001') };
        insert opps;

        Test.startTest();
        Database.executeBatch(new OpportunityProductBackfillBatch('T-P4-05', 2026, 2026), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId IN :opps],
            'A carrier with no resolvable family cannot produce a line');
    }

    @IsTest
    static void refusesWithoutABatchId() {
        Boolean threw = false;
        try {
            new OpportunityProductBackfillBatch('  ', 2025, 2026);
        } catch (OpportunityProductBackfillBatch.BackfillException e) {
            threw = true;
        }
        System.assert(threw, 'Without a batch id the run cannot be reconciled or rolled back');
    }
}
