@IsTest
private class QualifiedConversionBatchTest {

    @TestSetup
    static void setup() {
        Id profileId = [SELECT ProfileId FROM User WHERE Id = :UserInfo.getUserId()].ProfileId;
        User u = new User(
            FirstName = 'Conv', LastName = 'Runner',
            Email = 'convrunner@test.example.com',
            Username = 'convrunner_' + System.now().getTime() + '@test.example.com',
            Alias = 'convr', ProfileId = profileId,
            TimeZoneSidKey = 'America/Chicago', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Lead_Migration_Runner' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    @IsTest
    static void testQualifiedConversion() {
        User runner = [SELECT Id FROM User WHERE Alias = 'convr' LIMIT 1];
        insert new Carrier__c(Name = 'Other');   // required Opportunity.Carrier_Lookup__c target
        Id leadId;
        System.runAs(runner) {
            Lead ld = new Lead(FirstName = 'Q', LastName = 'ConvertMe', Company = 'T',
                               Lead_Type__c = 'Harris Health', Status = 'Qualified');
            insert ld;
            leadId = ld.Id;

            Test.startTest();
            Database.executeBatch(new QualifiedConversionBatch('TEST-CONV'), 100);
            Test.stopTest();
        }

        Lead after = [SELECT IsConverted, ConvertedOpportunityId, ConvertedAccountId,
                             Legacy_Lead_Status__c, Transformation_Result__c, Migration_Batch_Id__c,
                             Exception_Reason__c
                      FROM Lead WHERE Id = :leadId];
        Assert.isTrue(after.IsConverted, 'Lead should be converted. ExceptionReason=' + after.Exception_Reason__c);
        Assert.areEqual('Converted', after.Transformation_Result__c);
        Assert.areEqual('Qualified', after.Legacy_Lead_Status__c, 'legacy preserved');
        Assert.areNotEqual(null, after.ConvertedAccountId, 'Account created');

        // Opportunity is created manually (not via conversion), linked to the converted Account
        List<Opportunity> opps = [SELECT StageName, Type, CloseDate, Opportunity_Sub_Type__c
                                  FROM Opportunity WHERE AccountId = :after.ConvertedAccountId];
        Assert.areEqual(1, opps.size(), 'One Opportunity created for the converted Account');
        Assert.areEqual('Qualification', opps[0].StageName, 'Opp stage default');
        Assert.areEqual('Other', opps[0].Type, 'Opp type default');
        Assert.areEqual('Other', opps[0].Opportunity_Sub_Type__c, 'Opp sub type default');
        Assert.areEqual(Date.today().addDays(7), opps[0].CloseDate, 'Opp close date default');
    }
}
