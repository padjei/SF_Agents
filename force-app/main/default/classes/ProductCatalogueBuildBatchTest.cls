/**
 * Covers phase 02, the Product catalogue build.
 *
 * The point being proved is the direction of travel: products are derived from the Opportunity's
 * plan fields, because Production Enrollments carry none. Two Opportunities on the same plan must
 * yield one Product, and a carrier whose category is a carrier name rather than a family must be
 * rejected rather than guessed at.
 */
@IsTest
private class ProductCatalogueBuildBatchTest {

    private static Carrier__c makeCarrier(String name, String category) {
        Carrier__c c = new Carrier__c(Name = name, Category__c = category);
        insert c;
        return c;
    }

    private static Opportunity makeOpp(String name, Carrier__c carrier, String planName,
                                       String identifier, Date effective, String oppType) {
        Account a = [SELECT Id FROM Account LIMIT 1];
        return new Opportunity(
            Name                    = name,
            AccountId               = a.Id,
            StageName               = 'Needs Analysis',
            CloseDate               = effective,
            Type                    = oppType,
            Opportunity_Sub_Type__c = 'ACA',
            Carrier_Lookup__c       = carrier.Id,
            Plan_Name__c            = planName,
            Medicare_Plan_ID__c     = identifier,
            Effective_Date__c       = effective
        );
    }

    @TestSetup
    static void seed() {
        insert new Account(Name = 'Catalogue Test Household');
    }

    @IsTest
    static void buildsOneProductPerDistinctPlan() {
        Carrier__c aca = makeCarrier('Catalogue ACA Carrier', 'ACA');
        Date eff = Date.newInstance(2026, 1, 1);

        // Two Opportunities on the SAME plan, one on a different plan.
        insert new List<Opportunity>{
            makeOpp('Cat A', aca, 'Silver 70 HMO', 'H1234-001', eff, 'ACA'),
            makeOpp('Cat B', aca, 'Silver 70 HMO', 'H1234-001', eff, 'ACA'),
            makeOpp('Cat C', aca, 'Gold 80 PPO',  'H1234-002', eff, 'ACA')
        };

        Test.startTest();
        Database.executeBatch(new ProductCatalogueBuildBatch('T-CAT-01', 2026, 2026), 200);
        Test.stopTest();

        List<Product2> built = [
            SELECT Name, Family, IsActive, Carrier__c, Plan_Identifier__c, Coverage_Year__c,
                   Product_Key__c, Migration_Batch_Id__c
            FROM Product2 WHERE Migration_Batch_Id__c = 'T-CAT-01'
        ];
        System.assertEquals(2, built.size(),
            'Two Opportunities sharing a plan must collapse to one Product, giving two in total');
        for (Product2 p : built) {
            System.assertEquals('ACA', p.Family, 'Family comes from the carrier category');
            System.assertEquals(true, p.IsActive, 'A migrated product must be sellable');
            System.assertEquals('2026', p.Coverage_Year__c, 'Coverage year comes from the effective date');
            System.assertEquals(aca.Id, p.Carrier__c, 'The product must point at the carrier');
            System.assertNotEquals(null, p.Product_Key__c, 'The unique key is what makes a re-run safe');
        }
    }

    @IsTest
    static void rerunCreatesNothingNew() {
        Carrier__c aca = makeCarrier('Rerun ACA Carrier', 'ACA');
        Date eff = Date.newInstance(2026, 3, 1);
        insert makeOpp('Rerun A', aca, 'Bronze 60 EPO', 'H9999-001', eff, 'ACA');

        // First pass, run to completion.
        Test.startTest();
        Database.executeBatch(new ProductCatalogueBuildBatch('T-CAT-02', 2026, 2026), 200);
        Test.stopTest();

        Integer afterFirst = [SELECT COUNT() FROM Product2 WHERE Coverage_Year__c = '2026'];

        // Second pass, executed synchronously so it runs inside the same test.
        ProductCatalogueBuildBatch second = new ProductCatalogueBuildBatch('T-CAT-03', 2026, 2026);
        List<Opportunity> scope = [
            SELECT Id, Plan_Name__c, Plan_HIOS__c, Medicare_Plan_ID__c, Effective_Date__c,
                   Carrier_Lookup__c, Carrier_Lookup__r.Name, Carrier_Lookup__r.Category__c
            FROM Opportunity WHERE Plan_Name__c = 'Bronze 60 EPO'
        ];
        second.execute(null, scope);

        Integer afterSecond = [SELECT COUNT() FROM Product2 WHERE Coverage_Year__c = '2026'];
        System.assertEquals(afterFirst, afterSecond,
            'A second run over the same Opportunities must not add a duplicate product');
    }

    @IsTest
    static void carrierWithoutAResolvableFamilyIsSkipped() {
        // 'Select Health' is one of the carrier NAMES polluting the category picklist.
        Carrier__c odd = makeCarrier('Odd Category Carrier', 'Other');
        Date eff = Date.newInstance(2026, 6, 1);
        insert makeOpp('Odd A', odd, 'Mystery Plan', 'H0000-000', eff, 'Other');

        Test.startTest();
        Database.executeBatch(new ProductCatalogueBuildBatch('T-CAT-04', 2026, 2026), 200);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Product2 WHERE Migration_Batch_Id__c = 'T-CAT-04'],
            'A carrier category that is not a product family must be reported, not guessed at');
    }

    @IsTest
    static void familyMappingCoversTheRealCategories() {
        System.assertEquals('ACA', ProductCatalogueBuildBatch.toFamily('ACA'));
        System.assertEquals('Medicare', ProductCatalogueBuildBatch.toFamily('medicare'));
        System.assertEquals('Ancillary', ProductCatalogueBuildBatch.toFamily('Dental'));
        System.assertEquals('Ancillary', ProductCatalogueBuildBatch.toFamily('Vision'));
        System.assertEquals('Ancillary', ProductCatalogueBuildBatch.toFamily('Ancillary'));
        System.assertEquals(null, ProductCatalogueBuildBatch.toFamily('Select Health'),
            'A carrier name is not a family');
        System.assertEquals(null, ProductCatalogueBuildBatch.toFamily(null));
    }

    @IsTest
    static void keyIsStableAndCaseInsensitive() {
        Carrier__c c = makeCarrier('Key Test Carrier', 'ACA');
        String a = ProductCatalogueBuildBatch.buildKey(c.Id, 'Silver 70 HMO', 'H1234-001', '2026');
        String b = ProductCatalogueBuildBatch.buildKey(c.Id, ' silver 70 hmo ', 'h1234-001', '2026');
        System.assertEquals(a, b, 'Casing and padding must not create a second product for one plan');

        String noId = ProductCatalogueBuildBatch.buildKey(c.Id, 'Silver 70 HMO', null, '2026');
        System.assertNotEquals(a, noId, 'A plan with no identifier is a different key, not the same one');
    }

    @IsTest
    static void refusesWithoutABatchId() {
        Boolean threw = false;
        try {
            new ProductCatalogueBuildBatch(null, 2025, 2026);
        } catch (ProductCatalogueBuildBatch.CatalogueException e) {
            threw = true;
        }
        System.assert(threw, 'Without a batch id the run cannot be reconciled or rolled back');
    }
}
