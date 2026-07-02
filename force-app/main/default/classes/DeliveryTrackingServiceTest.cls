@isTest
private class DeliveryTrackingServiceTest {

    @isTest
    static void testGetProviderAttributes_ReturnsThreeAttributes() {
        Test.startTest();
        List<industriesintegrationfwk.ApexProviderAttr> attrs = DeliveryTrackingService.getProviderAttributes();
        Test.stopTest();

        System.assertNotEquals(null, attrs, 'Provider attributes list must not be null');
        System.assertEquals(3, attrs.size(),
            'DeliveryTrackingService should expose 3 provider attributes (NamedCredential, TimeoutMs, Callback_URL)');
    }

    @isTest
    static void testGetProviderAttributes_IsIdempotent() {
        List<industriesintegrationfwk.ApexProviderAttr> first = DeliveryTrackingService.getProviderAttributes();
        List<industriesintegrationfwk.ApexProviderAttr> second = DeliveryTrackingService.getProviderAttributes();

        System.assertEquals(first.size(), second.size(),
            'getProviderAttributes should return the same count on repeated calls');
    }

    @isTest
    static void testGetProviderAttributes_NoNullEntries() {
        List<industriesintegrationfwk.ApexProviderAttr> attrs = DeliveryTrackingService.getProviderAttributes();

        for (industriesintegrationfwk.ApexProviderAttr attr : attrs) {
            System.assertNotEquals(null, attr, 'No attribute entry should be null');
        }
    }
}