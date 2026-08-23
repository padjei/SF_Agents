@IsTest
private class LeadMigrationUtilsTest {

    @TestSetup
    static void setup() {
        Id profileId = [SELECT ProfileId FROM User WHERE Id = :UserInfo.getUserId()].ProfileId;
        User u = new User(
            FirstName = 'Util', LastName = 'Runner',
            Email = 'utilrunner@test.example.com',
            Username = 'utilrunner_' + System.now().getTime() + '@test.example.com',
            Alias = 'utir', ProfileId = profileId,
            TimeZoneSidKey = 'America/Chicago', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Lead_Migration_Runner' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    @IsTest
    static void testMigrationAndReconciliation() {
        User runner = [SELECT Id FROM User WHERE Alias = 'utir' LIMIT 1];
        System.runAs(runner) {
            insert new List<Lead>{
                new Lead(LastName = 'U InProgress',   Company = 'T', Lead_Type__c = 'Harris Health', Status = 'In Progress'),
                new Lead(LastName = 'U Disqualified', Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Disqualified'),
                new Lead(LastName = 'U Prospect',     Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Prospect')
            };

            Test.startTest();
            Database.executeBatch(new LeadStatusMigrationBatch('UTIL-RECON'), 200);
            Test.stopTest();

            Map<String, Integer> results = LeadMigrationReconciliation.resultCounts('UTIL-RECON');
            Assert.areEqual(2, results.get('Migrated'), 'In Progress + Disqualified migrated');
            Assert.areEqual(1, results.get('Exception'), 'Prospect -> exception');
            Assert.areEqual(3, LeadMigrationReconciliation.processedCount('UTIL-RECON'), 'all 3 processed');
            Assert.areEqual(1, LeadMigrationReconciliation.exceptions('UTIL-RECON').size(), 'one exception for Ops');
            Assert.isTrue(LeadMigrationReconciliation.statusCounts().size() > 0);
            LeadMigrationReconciliation.logSnapshot('TEST-POST');
        }
    }

    @IsTest
    static void testRollback() {
        User runner = [SELECT Id FROM User WHERE Alias = 'utir' LIMIT 1];
        System.runAs(runner) {
            // Leads already in a migrated state (In Progress -> Contact Attempted)
            Lead l = new Lead(LastName = 'R Rollback', Company = 'T', Lead_Type__c = 'Harris Health',
                Status = 'Contact Attempted', Legacy_Lead_Status__c = 'In Progress',
                Migration_Batch_Id__c = 'RB-TEST', Transformation_Result__c = 'Migrated',
                Reconciliation_Status__c = 'Pending', Migration_Date_Time__c = System.now());
            insert l;

            Test.startTest();
            Database.executeBatch(new LeadMigrationRollbackBatch('RB-TEST'), 200);
            Test.stopTest();

            Lead after = [SELECT Status, Legacy_Lead_Status__c, Migration_Batch_Id__c,
                                 Transformation_Result__c
                          FROM Lead WHERE Id = :l.Id];
            Assert.areEqual('In Progress', after.Status, 'status restored to legacy value');
            Assert.areEqual(null, after.Migration_Batch_Id__c, 'batch id cleared');
            Assert.areEqual(null, after.Legacy_Lead_Status__c, 'legacy field cleared');
            Assert.areEqual(null, after.Transformation_Result__c, 'result cleared');
        }
    }
}
