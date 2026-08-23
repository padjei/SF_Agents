@IsTest
private class LeadStatusMigrationBatchTest {

    @TestSetup
    static void setup() {
        // Setup-object DML isolated here to avoid MIXED_DML with Lead DML in the test method.
        Id profileId = [SELECT ProfileId FROM User WHERE Id = :UserInfo.getUserId()].ProfileId;
        User u = new User(
            FirstName = 'Mig', LastName = 'Runner',
            Email = 'migrunner@test.example.com',
            Username = 'migrunner_' + System.now().getTime() + '@test.example.com',
            Alias = 'migr', ProfileId = profileId,
            TimeZoneSidKey = 'America/Chicago', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Lead_Migration_Runner' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    // Status remap / exception / New-skip paths, run as the bypass-enabled migration runner.
    @IsTest
    static void testStatusMigration() {
        User runner = [SELECT Id FROM User WHERE Alias = 'migr' LIMIT 1];
        System.runAs(runner) {
            List<Lead> leads = new List<Lead>{
                new Lead(LastName = 'T InProgress',   Company = 'T', Lead_Type__c = 'Harris Health', Status = 'In Progress'),
                new Lead(LastName = 'T Disqualified', Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Disqualified'),
                new Lead(LastName = 'T Disengaged',   Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Disengaged'),
                new Lead(LastName = 'T FollowUp',     Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Follow Up'),
                new Lead(LastName = 'T Prospect',     Company = 'T', Lead_Type__c = 'Harris Health', Status = 'Prospect'),
                new Lead(LastName = 'T NewLead',      Company = 'T', Lead_Type__c = 'Harris Health', Status = 'New')
            };
            insert leads;

            Test.startTest();
            Database.executeBatch(new LeadStatusMigrationBatch('TEST-BATCH'), 200);
            Test.stopTest();
        }

        Map<String, Lead> byName = new Map<String, Lead>();
        for (Lead l : [SELECT LastName, Status, Legacy_Lead_Status__c, Transformation_Result__c,
                              Closed_Reason__c, Migration_Batch_Id__c
                       FROM Lead WHERE Company = 'T']) {
            byName.put(l.LastName, l);
        }

        Assert.areEqual('Contact Attempted', byName.get('T InProgress').Status, 'In Progress -> Contact Attempted');
        Assert.areEqual('Migrated', byName.get('T InProgress').Transformation_Result__c);
        Assert.areEqual('In Progress', byName.get('T InProgress').Legacy_Lead_Status__c, 'legacy preserved');
        Assert.areEqual('Closed', byName.get('T Disqualified').Status);
        Assert.areEqual('Disqualified', byName.get('T Disqualified').Closed_Reason__c, 'closed reason set');
        Assert.areEqual('Exhausted', byName.get('T Disengaged').Status);
        Assert.areEqual('Contact Attempted', byName.get('T FollowUp').Status);
        Assert.areEqual('Exception', byName.get('T Prospect').Transformation_Result__c, 'ambiguous -> exception');
        Assert.areEqual('New', byName.get('T NewLead').Status);
        Assert.areEqual(null, byName.get('T NewLead').Migration_Batch_Id__c, 'New untouched');
    }

    // Re-label path for already-converted Leads. Updating a converted Lead requires Modify All Data,
    // which the runAs migration user cannot hold via a permission set, so this runs as the current
    // (admin) test user — the production migration runner is likewise a System Administrator.
    @IsTest
    static void testConvertedLeadRelabel() {
        Lead qConv = new Lead(LastName = 'RelabelMe', Company = 'T',
                              Lead_Type__c = 'Harris Health', Status = 'Qualified');
        insert qConv;
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(qConv.Id);
        lc.setConvertedStatus('Converted');
        lc.setDoNotCreateOpportunity(true);
        Database.convertLead(lc);
        update new Lead(Id = qConv.Id, Status = 'Qualified');   // converted-but-Qualified anomaly

        Test.startTest();
        Database.executeBatch(new LeadStatusMigrationBatch('TEST-RELABEL'), 200);
        Test.stopTest();

        Lead after = [SELECT Status, IsConverted, Transformation_Result__c, Legacy_Lead_Status__c
                      FROM Lead WHERE Id = :qConv.Id];
        Assert.isTrue(after.IsConverted, 'still converted');
        Assert.areEqual('Converted', after.Status, 'converted Lead relabeled to Converted');
        Assert.areEqual('Converted', after.Transformation_Result__c);
        Assert.areEqual('Qualified', after.Legacy_Lead_Status__c, 'legacy preserved');
    }
}
