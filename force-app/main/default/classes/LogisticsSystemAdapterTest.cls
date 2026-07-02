@isTest
private class LogisticsSystemAdapterTest {

    @TestSetup
    static void setup() {
        Account acc = TestDataFactory.createAccount('Logistics Test Account', true);
        Contract c = TestDataFactory.createContract(acc.Id, 12, true);

        c.Status = 'Activated';
        update c;

        Order o = TestDataFactory.createOrder(acc.Id, c.Id, true);

        Product2 prod = TestDataFactory.createProduct('Logistics Test Product', true);
        PricebookEntry pbe = TestDataFactory.createPricebookEntry(prod.Id, 500, true);

        o.Pricebook2Id = Test.getStandardPricebookId();
        update o;

        TestDataFactory.createOrderItem(o.Id, pbe.Id, 2, 500, true);
    }

    @isTest
    static void testSaveTrackingReference_SetsTrackingRefOnDescription() {
        OrderItem oi = [SELECT Id, Description FROM OrderItem LIMIT 1];

        Test.startTest();
        LogisticsSystemAdapter.saveTrackingReference(oi.Id);
        Test.stopTest();

        OrderItem updated = [SELECT Id, Description FROM OrderItem WHERE Id = :oi.Id];
        System.assertNotEquals(null, updated.Description, 'Description should be populated');
        System.assert(updated.Description.startsWith('TrackingRef:'),
            'Description must start with TrackingRef:. Actual: ' + updated.Description);
        System.assert(updated.Description.contains('TRK-'),
            'Description must contain TRK- tracking code. Actual: ' + updated.Description);
    }

    @isTest
    static void testSaveTrackingReference_OverwritesPreviousDescription() {
        OrderItem oi = [SELECT Id, Description FROM OrderItem LIMIT 1];
        oi.Description = 'OldValue';
        update oi;

        Test.startTest();
        LogisticsSystemAdapter.saveTrackingReference(oi.Id);
        Test.stopTest();

        OrderItem updated = [SELECT Id, Description FROM OrderItem WHERE Id = :oi.Id];
        System.assert(updated.Description.startsWith('TrackingRef:'),
            'saveTrackingReference should overwrite old description. Actual: ' + updated.Description);
    }

    @isTest
    static void testGetProviderAttributes_ReturnsTwoAttributes() {
        Test.startTest();
        List<industriesintegrationfwk.ApexProviderAttr> attrs = LogisticsSystemAdapter.getProviderAttributes();
        Test.stopTest();

        System.assertNotEquals(null, attrs, 'Provider attributes must not be null');
        System.assertEquals(2, attrs.size(),
            'LogisticsSystemAdapter should have 2 provider attributes (NamedCredential, TimeoutMs)');
    }

    @isTest
    static void testGetProviderAttributes_NoNullEntries() {
        List<industriesintegrationfwk.ApexProviderAttr> attrs = LogisticsSystemAdapter.getProviderAttributes();

        for (industriesintegrationfwk.ApexProviderAttr attr : attrs) {
            System.assertNotEquals(null, attr, 'No attribute entry should be null');
        }
    }
}