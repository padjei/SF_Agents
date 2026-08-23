/**
 * Covers the two Opportunity-creation batches: from Enrollments, and from Leads.
 *
 * The behaviours worth proving are the refusals, not the creations. A migration that creates
 * Opportunities is easy; one that declines to create them where the evidence is missing is what the
 * remediation guide actually asks for.
 */
@IsTest
private class OpportunityCreationBatchTest {

    // ---------- Enrollment to Opportunity ----------

    @IsTest
    static void createsOneOpportunityPerOrphanedEnrollment() {
        Account a = new Account(Name = 'Enr Migration Household');
        insert a;
        List<Enrollment__c> enrs = new List<Enrollment__c>{
            new Enrollment__c(Account__c = a.Id, Coverage_Year__c = '2026', Stage__c = 'Enrolled'),
            new Enrollment__c(Account__c = a.Id, Coverage_Year__c = '2025', Stage__c = 'Enrolled')
        };
        insert enrs;

        Test.startTest();
        Database.executeBatch(
            new EnrollmentToOpportunityBatch('T-E2O-01', new Set<String>{ '2025', '2026' }), 50);
        Test.stopTest();

        List<Opportunity> created = [
            SELECT Name, AccountId, StageName, Opportunity_Sub_Stage__c, Coverage_Year__c, Migration_Batch_Id__c
            FROM Opportunity WHERE Migration_Batch_Id__c = 'T-E2O-01'
        ];
        System.assertEquals(2, created.size(), 'One Opportunity per orphaned Enrollment');
        for (Opportunity o : created) {
            System.assertEquals('Discovery', o.StageName,
                'Without a product nothing beyond Discovery is reachable, so that is where they land');
            System.assertEquals(a.Id, o.AccountId, 'The Opportunity belongs to the household');
            System.assert(o.Name.contains('Enr Migration Household'), 'Named for the household and year');
        }

        for (Enrollment__c e : [SELECT Opportunity__c FROM Enrollment__c WHERE Id IN :enrs]) {
            System.assertNotEquals(null, e.Opportunity__c,
                'The link must be written back, or a re-run would create a second Opportunity');
        }
    }

    @IsTest
    static void rerunDoesNotCreateASecondOpportunity() {
        Account a = new Account(Name = 'Enr Rerun Household');
        insert a;
        insert new Enrollment__c(Account__c = a.Id, Coverage_Year__c = '2026', Stage__c = 'Enrolled');

        Test.startTest();
        Database.executeBatch(
            new EnrollmentToOpportunityBatch('T-E2O-02', new Set<String>{ '2026' }), 50);
        Test.stopTest();

        Integer afterFirst = [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-E2O-02'];
        System.assertEquals(1, afterFirst, 'First pass creates one');

        // Second pass, synchronous - the linked Enrollment is now excluded by the query.
        EnrollmentToOpportunityBatch second = new EnrollmentToOpportunityBatch('T-E2O-03', new Set<String>{ '2026' });
        second.execute(null, [
            SELECT Id, Name, Account__c, Account__r.Name, Coverage_Year__c, Effective_Date__c, Stage__c
            FROM Enrollment__c WHERE Opportunity__c = null AND Coverage_Year__c = '2026'
        ]);
        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-E2O-03'],
            'A re-run must find nothing left to do');
    }

    @IsTest
    static void enrollmentWithNoAccountIsReported() {
        // Account__c is required on Enrollment, so this state cannot be inserted - which is why the
        // guard is exercised against an in-memory record. Production confirms the same: all 221,022
        // Enrollments carry an Account. The guard stays because a batch that assumes its input is
        // clean fails at volume rather than reporting.
        EnrollmentToOpportunityBatch b = new EnrollmentToOpportunityBatch('T-E2O-04', new Set<String>{ '2026' });
        Test.startTest();
        b.execute(null, new List<Enrollment__c>{
            new Enrollment__c(Coverage_Year__c = '2026', Stage__c = 'Enrolled')
        });
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-E2O-04'],
            'No household means no Opportunity');
        System.assertEquals(1, b.summary.failed, 'It must appear in the exception count');
    }

    @IsTest
    static void enrollmentBatchRefusesToRunUnscoped() {
        Boolean threw = false;
        try {
            new EnrollmentToOpportunityBatch('T-E2O-05', new Set<String>());
        } catch (EnrollmentToOpportunityBatch.EnrollmentMigrationException e) {
            threw = true;
        }
        System.assert(threw, 'An unscoped run would create 205,883 Opportunities and must be refused');
    }

    // ---------- Lead to Opportunity ----------

    private static Lead makeLead(String lastName, String status, String disqReason, Datetime firstContact) {
        return new Lead(
            LastName = lastName, Company = lastName + ' Household', Status = status,
            Disqualification_Reason__c = disqReason, First_Contact_Date__c = firstContact,
            Number_of_Attempts__c = 3, Lead_Type__c = 'Keystone Advisors'
        );
    }

    @IsTest
    static void qualifiedWithContactBecomesAnOpenOpportunity() {
        Lead ld = makeLead('Qualified Contacted', 'Qualified', null, System.now().addDays(-5));
        insert ld;

        Test.startTest();
        Database.executeBatch(new LeadToOpportunityBatch('T-L2O-01', 6), 50);
        Test.stopTest();

        List<Opportunity> created = [
            SELECT StageName, Opportunity_Sub_Stage__c, Source_Lead__c
            FROM Opportunity WHERE Migration_Batch_Id__c = 'T-L2O-01'
        ];
        System.assertEquals(1, created.size(), 'A contacted Qualified Lead has a real journey');
        System.assertEquals('Discovery', created[0].StageName);
        System.assertEquals('Contacted', created[0].Opportunity_Sub_Stage__c);
        System.assertEquals(ld.Id, created[0].Source_Lead__c,
            'The source Lead must be preserved for reconciliation');
    }

    @IsTest
    static void leadWithNoSuccessfulContactGetsNothing() {
        Lead ld = makeLead('Never Contacted', 'Qualified', null, null);
        insert ld;

        Test.startTest();
        Database.executeBatch(new LeadToOpportunityBatch('T-L2O-02', 6), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-L2O-02'],
            'No successful contact means no Opportunity, whatever the status says');
    }

    @IsTest
    static void followUpIsNeverConvertedOnStatusAlone() {
        Lead ld = makeLead('Follow Up Lead', 'Follow Up', null, System.now().addDays(-2));
        insert ld;

        Test.startTest();
        Database.executeBatch(new LeadToOpportunityBatch('T-L2O-03', 6), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-L2O-03'],
            'Follow Up stays In Cadence - it is not evidence of a journey');
    }

    @IsTest
    static void disqualifiedWithAMappedReasonBecomesClosedLost() {
        Lead ld = makeLead('Disq Mapped', 'Disqualified', 'No SEP', System.now().addDays(-9));
        insert ld;

        Test.startTest();
        Database.executeBatch(new LeadToOpportunityBatch('T-L2O-04', 6), 50);
        Test.stopTest();

        List<Opportunity> created = [
            SELECT StageName, Close_Disposition__c, Loss_Reason__c
            FROM Opportunity WHERE Migration_Batch_Id__c = 'T-L2O-04'
        ];
        System.assertEquals(1, created.size(), 'A contacted, reasoned disqualification is a lost journey');
        System.assertEquals('Closed Lost', created[0].StageName);
        System.assertEquals('Not Eligible', created[0].Close_Disposition__c);
        System.assertEquals('No available SEP', created[0].Loss_Reason__c,
            'The reason must map onto the deployed close reasons, not the guide list');
    }

    @IsTest
    static void disqualifiedWithNoReasonIsReported() {
        Lead ld = makeLead('Disq Blank', 'Disqualified', null, System.now().addDays(-9));
        insert ld;

        Test.startTest();
        Database.executeBatch(new LeadToOpportunityBatch('T-L2O-05', 6), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-L2O-05'],
            'Closed Lost needs a valid Close Reason - 81% of Production disqualifications have none');
    }

    @IsTest
    static void unmappedDisqualificationReasonIsReported() {
        LeadToOpportunityBatch b = new LeadToOpportunityBatch('T-L2O-06', 6);
        System.assertEquals(null, b.resolveClosure('No part A and/or B'),
            'A reason with no approved equivalent must not be forced into the nearest-looking value');
        System.assertEquals(null, b.resolveClosure(null));
        System.assertEquals('Other Coverage', b.resolveClosure('Has Medicaid')[0]);
        System.assertEquals('Medicaid', b.resolveClosure('has medicaid')[1], 'Matching is case-insensitive');
    }

    @IsTest
    static void leadBatchRefusesWithoutABatchId() {
        Boolean threw = false;
        try {
            new LeadToOpportunityBatch(null, 6);
        } catch (LeadToOpportunityBatch.LeadMigrationException e) {
            threw = true;
        }
        System.assert(threw, 'Without a batch id the run cannot be reconciled or rolled back');
    }

    // The batch converts eligible Leads itself, so tests seed unconverted Leads and let it run.
}
