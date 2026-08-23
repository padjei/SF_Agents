/**
 * Test class for YearlyTrackerTriggerHandler and YearlyTrackerContactSync trigger.
 * Tests all sync scenarios including insert, update, delete, and bulk operations.
 *
 * Note: Enrollment_Status__c, Member_Portal_URL__c, and Is_Harris_Health__c are
 * formula fields on Yearly_Tracker__c and cannot be set directly in tests.
 * Tests focus on Year__c (which is writeable) and verify sync behavior.
 */
@isTest
private class YearlyTrackerTriggerHandler_Test {

    /**
     * Creates test data: Account with Contacts.
     */
    @TestSetup
    static void setupTestData() {
        // Create test Account
        Account testAccount = new Account(Name = 'Test Account');
        insert testAccount;

        // Create test Contacts
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 3; i++) {
            contacts.add(new Contact(
                FirstName = 'Test',
                LastName = 'Contact ' + i,
                AccountId = testAccount.Id
            ));
        }
        insert contacts;
    }

    /**
     * Test: Single YT insert populates Contact fields.
     */
    @isTest
    static void testSingleYTInsert() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert yt;
        Test.stopTest();

        // Verify all Contacts were updated with the Year field
        List<Contact> contacts = [
            SELECT Latest_YT_Coverage_Year__c, Latest_YT_Enrollment_Status__c,
                   Latest_YT_Member_Portal_URL__c, Latest_YT_Is_Harris_Health__c
            FROM Contact
            WHERE AccountId = :acc.Id
        ];

        System.assertEquals(3, contacts.size(), 'Should have 3 contacts');
        for (Contact c : contacts) {
            System.assertEquals('2024', c.Latest_YT_Coverage_Year__c, 'Coverage Year should be 2024');
            // Formula fields will be synced (value depends on formula logic)
        }
    }

    /**
     * Test: Multiple YTs with different years - highest year wins.
     */
    @isTest
    static void testMultipleYTsDifferentYears() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        // Insert older YT first
        Yearly_Tracker__c yt2023 = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2023'
        );
        insert yt2023;

        Test.startTest();
        // Insert newer YT
        Yearly_Tracker__c yt2025 = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2025'
        );
        insert yt2025;
        Test.stopTest();

        // Verify Contacts have 2025 values (highest year)
        Contact c = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];

        System.assertEquals('2025', c.Latest_YT_Coverage_Year__c, 'Should use highest year');
    }

    /**
     * Test: Same year YTs - most recently modified wins.
     * Verifies that when two YTs have the same year, the most recently
     * inserted/modified one is selected.
     */
    @isTest
    static void testSameYearIsNowRejected() {
        // This method previously proved the LastModifiedDate tie-break by creating two trackers for
        // one Account and Year. Yearly_Tracker_Key__c is unique on exactly that pair, so the
        // situation can no longer arise and the tie-break in the handler's ORDER BY is unreachable
        // by construction. What is worth asserting now is the guarantee that replaced it.
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Yearly_Tracker__c first = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert first;

        Test.startTest();
        try {
            insert new Yearly_Tracker__c(
                Account__c = acc.Id,
                Year__c = '2024'
            );
            System.assert(false, 'A second tracker for the same Account and Year must be rejected');
        } catch (DmlException e) {
            System.assertEquals(StatusCode.DUPLICATE_VALUE, e.getDmlType(0), e.getMessage());
        }
        Test.stopTest();

        System.assertEquals(1, [
            SELECT COUNT() FROM Yearly_Tracker__c WHERE Account__c = :acc.Id AND Year__c = '2024'
        ]);
    }

    /**
     * Test: YT update triggers Contact sync.
     */
    @isTest
    static void testYTUpdate() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert yt;

        // Verify initial sync
        Contact cBefore = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];
        System.assertEquals('2024', cBefore.Latest_YT_Coverage_Year__c, 'Initial Year should be 2024');

        Test.startTest();
        // Update the year (only writeable field we can change)
        yt.Year__c = '2025';
        update yt;
        Test.stopTest();

        Contact cAfter = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];

        System.assertEquals('2025', cAfter.Latest_YT_Coverage_Year__c, 'Year should be updated to 2025');
    }

    /**
     * Test: Delete last YT clears Contact fields.
     */
    @isTest
    static void testDeleteLastYTClearsFields() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert yt;

        // Verify fields are populated
        Contact cBefore = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];
        System.assertEquals('2024', cBefore.Latest_YT_Coverage_Year__c, 'Field should be populated before delete');

        Test.startTest();
        delete yt;
        Test.stopTest();

        // Verify fields are cleared
        Contact cAfter = [
            SELECT Latest_YT_Coverage_Year__c, Latest_YT_Enrollment_Status__c,
                   Latest_YT_Member_Portal_URL__c, Latest_YT_Is_Harris_Health__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];

        System.assertEquals(null, cAfter.Latest_YT_Coverage_Year__c, 'Coverage Year should be null');
        System.assertEquals(null, cAfter.Latest_YT_Enrollment_Status__c, 'Enrollment Status should be null');
        System.assertEquals(null, cAfter.Latest_YT_Member_Portal_URL__c, 'Portal URL should be null');
        System.assertEquals(false, cAfter.Latest_YT_Is_Harris_Health__c, 'Is Harris Health should be false');
    }

    /**
     * Test: Delete non-last YT updates to remaining most recent.
     */
    @isTest
    static void testDeleteNonLastYT() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        // Insert two YTs
        Yearly_Tracker__c yt2023 = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2023'
        );
        insert yt2023;

        Yearly_Tracker__c yt2025 = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2025'
        );
        insert yt2025;

        // Verify 2025 values are showing
        Contact cBefore = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];
        System.assertEquals('2025', cBefore.Latest_YT_Coverage_Year__c, 'Should show 2025 before delete');

        Test.startTest();
        // Delete the 2025 YT
        delete yt2025;
        Test.stopTest();

        // Verify 2023 values are now showing (fallback)
        Contact cAfter = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
            LIMIT 1
        ];

        System.assertEquals('2023', cAfter.Latest_YT_Coverage_Year__c, 'Should fall back to 2023');
    }

    /**
     * Test: Bulk insert of 50 YTs across multiple Accounts.
     */
    @isTest
    static void testBulkInsert() {
        // Create additional Accounts with Contacts
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 50; i++) {
            accounts.add(new Account(Name = 'Bulk Account ' + i));
        }
        insert accounts;

        List<Contact> contacts = new List<Contact>();
        for (Account acc : accounts) {
            contacts.add(new Contact(
                FirstName = 'Bulk',
                LastName = acc.Name,
                AccountId = acc.Id
            ));
        }
        insert contacts;

        // Create YTs for all accounts
        List<Yearly_Tracker__c> yearlyTrackers = new List<Yearly_Tracker__c>();
        for (Account acc : accounts) {
            yearlyTrackers.add(new Yearly_Tracker__c(
                Account__c = acc.Id,
                Year__c = '2024'
            ));
        }

        Test.startTest();
        insert yearlyTrackers;
        Test.stopTest();

        // Verify all contacts were updated
        List<Contact> updatedContacts = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId IN :accounts
        ];

        System.assertEquals(50, updatedContacts.size(), 'Should have 50 contacts');
        for (Contact c : updatedContacts) {
            System.assertEquals('2024', c.Latest_YT_Coverage_Year__c, 'Coverage Year should be 2024');
        }
    }

    /**
     * Test: Account with multiple Contacts - all get synced.
     */
    @isTest
    static void testMultipleContactsSync() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        // Add more contacts to existing account
        List<Contact> additionalContacts = new List<Contact>();
        for (Integer i = 0; i < 5; i++) {
            additionalContacts.add(new Contact(
                FirstName = 'Additional',
                LastName = 'Contact ' + i,
                AccountId = acc.Id
            ));
        }
        insert additionalContacts;

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert yt;
        Test.stopTest();

        // Verify all 8 contacts (3 from setup + 5 additional) were updated
        List<Contact> allContacts = [
            SELECT Latest_YT_Coverage_Year__c
            FROM Contact
            WHERE AccountId = :acc.Id
        ];

        System.assertEquals(8, allContacts.size(), 'Should have 8 contacts');
        for (Contact c : allContacts) {
            System.assertEquals('2024', c.Latest_YT_Coverage_Year__c, 'All contacts should be synced');
        }
    }

    /**
     * Test: Account with no Contacts - no errors.
     */
    @isTest
    static void testAccountWithNoContacts() {
        // Create account without contacts
        Account acc = new Account(Name = 'No Contact Account');
        insert acc;

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = acc.Id,
            Year__c = '2024'
        );
        insert yt;
        Test.stopTest();

        // Should not throw any errors
        System.assert(true, 'No errors should occur for account without contacts');
    }

    /**
     * Test: getMostRecentYTByAccount method directly.
     */
    @isTest
    static void testGetMostRecentYTByAccount() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        // Insert multiple YTs with different years
        List<Yearly_Tracker__c> yts = new List<Yearly_Tracker__c>();
        yts.add(new Yearly_Tracker__c(Account__c = acc.Id, Year__c = '2022'));
        yts.add(new Yearly_Tracker__c(Account__c = acc.Id, Year__c = '2024'));
        yts.add(new Yearly_Tracker__c(Account__c = acc.Id, Year__c = '2023'));
        insert yts;

        Test.startTest();
        Map<Id, Yearly_Tracker__c> result = YearlyTrackerTriggerHandler.getMostRecentYTByAccount(
            new Set<Id>{acc.Id}
        );
        Test.stopTest();

        System.assert(result.containsKey(acc.Id), 'Should contain account');
        Yearly_Tracker__c mostRecent = result.get(acc.Id);
        System.assertNotEquals(null, mostRecent, 'Should have a YT');
        System.assertEquals('2024', mostRecent.Year__c, 'Should return highest year');
    }

    /**
     * Test: Empty account set returns empty map.
     */
    @isTest
    static void testGetMostRecentYTByAccountEmptySet() {
        Test.startTest();
        Map<Id, Yearly_Tracker__c> result = YearlyTrackerTriggerHandler.getMostRecentYTByAccount(
            new Set<Id>()
        );
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty map for empty input');
    }

    /**
     * Test: Account with no YT returns null in map.
     */
    @isTest
    static void testGetMostRecentYTByAccountNoYT() {
        Account acc = new Account(Name = 'No YT Account');
        insert acc;

        Test.startTest();
        Map<Id, Yearly_Tracker__c> result = YearlyTrackerTriggerHandler.getMostRecentYTByAccount(
            new Set<Id>{acc.Id}
        );
        Test.stopTest();

        System.assert(result.containsKey(acc.Id), 'Should contain account');
        System.assertEquals(null, result.get(acc.Id), 'Should return null for account with no YT');
    }
}