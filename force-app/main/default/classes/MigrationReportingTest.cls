/**
 * Covers the Contact Role backfill and the reconciliation reporter.
 *
 * The reconciliation is the sign-off gate for every phase, so the behaviour that matters most is
 * that it refuses to balance when the numbers do not add up - a reporter that always says "balanced"
 * is worse than no reporter.
 */
@IsTest
private class MigrationReportingTest {

    private static final Date EFF = Date.newInstance(2026, 2, 1);

    private static Opportunity makeOpp(String name, Id accountId) {
        return new Opportunity(
            Name = name, AccountId = accountId, StageName = 'Needs Analysis',
            CloseDate = EFF, Effective_Date__c = EFF, Coverage_Year__c = '2026'
        );
    }

    // ---------- Contact Role backfill ----------

    @IsTest
    static void attachesHouseholdMembersFromTheJunctions() {
        Account a = new Account(Name = 'Role Backfill Household');
        insert a;
        List<Contact> people = new List<Contact>{
            new Contact(LastName = 'Primary Person', AccountId = a.Id),
            new Contact(LastName = 'Spouse Person', AccountId = a.Id)
        };
        insert people;

        Opportunity opp = makeOpp('Role Backfill Opp', a.Id);
        insert opp;
        Enrollment__c enr = new Enrollment__c(Account__c = a.Id, Opportunity__c = opp.Id,
                                              Coverage_Year__c = '2026', Stage__c = 'Enrolled');
        insert enr;
        insert new List<Enrollment_Contact_Junction__c>{
            new Enrollment_Contact_Junction__c(Enrollment__c = enr.Id, Contact__c = people[0].Id,
                                               Contact_Type__c = 'Primary'),
            new Enrollment_Contact_Junction__c(Enrollment__c = enr.Id, Contact__c = people[1].Id,
                                               Contact_Type__c = 'Spouse')
        };

        Test.startTest();
        Database.executeBatch(new ContactRoleBackfillBatch('T-OCR-01', 2026, 2026), 50);
        Test.stopTest();

        List<OpportunityContactRole> roles = [
            SELECT ContactId, IsPrimary, Role FROM OpportunityContactRole WHERE OpportunityId = :opp.Id
        ];
        System.assertEquals(2, roles.size(), 'Both household members should be attached');
        Integer primaries = 0;
        for (OpportunityContactRole r : roles) {
            if (r.IsPrimary) {
                primaries++;
            }
        }
        System.assertEquals(1, primaries,
            'Exactly one primary - Salesforce permits no more, and two would fail the whole chunk');
    }

    @IsTest
    static void householdWithNoPrimaryTypeStillGetsOne() {
        Account a = new Account(Name = 'No Primary Household');
        insert a;
        Contact c = new Contact(LastName = 'Dependent Only', AccountId = a.Id);
        insert c;
        Opportunity opp = makeOpp('No Primary Opp', a.Id);
        insert opp;
        Enrollment__c enr = new Enrollment__c(Account__c = a.Id, Opportunity__c = opp.Id,
                                              Coverage_Year__c = '2026', Stage__c = 'Enrolled');
        insert enr;
        insert new Enrollment_Contact_Junction__c(Enrollment__c = enr.Id, Contact__c = c.Id,
                                                  Contact_Type__c = 'Dependent');

        Test.startTest();
        Database.executeBatch(new ContactRoleBackfillBatch('T-OCR-02', 2026, 2026), 50);
        Test.stopTest();

        List<OpportunityContactRole> roles = [
            SELECT IsPrimary FROM OpportunityContactRole WHERE OpportunityId = :opp.Id
        ];
        System.assertEquals(1, roles.size(), 'The one member should be attached');
        System.assertEquals(true, roles[0].IsPrimary,
            'Something must be primary, or downstream automation finds no primary applicant');
    }

    @IsTest
    static void opportunityWithNoReachableMembersIsReported() {
        Account a = new Account(Name = 'No Members Household');
        insert a;
        Opportunity opp = makeOpp('No Members Opp', a.Id);
        insert opp;   // no Enrollment, so no junctions

        ContactRoleBackfillBatch b = new ContactRoleBackfillBatch('T-OCR-03', 2026, 2026);
        Test.startTest();
        b.execute(null, new List<Opportunity>{ opp });
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM OpportunityContactRole WHERE OpportunityId = :opp.Id],
            'Nothing to attach means nothing is attached');
        System.assertEquals(1, b.summary.failed, 'It must appear in the exception count');
    }

    @IsTest
    static void contactTypeMapping() {
        System.assertEquals(true, ContactRoleBackfillBatch.isPrimaryType('Primary Applicant'));
        System.assertEquals(true, ContactRoleBackfillBatch.isPrimaryType('primary'));
        System.assertEquals(false, ContactRoleBackfillBatch.isPrimaryType('Spouse'));
        System.assertEquals(false, ContactRoleBackfillBatch.isPrimaryType(null));
        System.assertEquals('Decision Maker', ContactRoleBackfillBatch.toRole('Primary'));
        System.assertEquals('Other', ContactRoleBackfillBatch.toRole('Dependent'));
        System.assertEquals('Other', ContactRoleBackfillBatch.toRole(null));
    }

    @IsTest
    static void contactRoleBatchRefusesWithoutABatchId() {
        Boolean threw = false;
        try {
            new ContactRoleBackfillBatch(null, 2025, 2026);
        } catch (ContactRoleBackfillBatch.ContactRoleException e) {
            threw = true;
        }
        System.assert(threw, 'Without a batch id the run cannot be reconciled or rolled back');
    }

    // ---------- Reconciliation ----------

    @IsTest
    static void reconciliationBalancesOnlyWhenTheNumbersAddUp() {
        Account a = new Account(Name = 'Recon Household');
        insert a;
        List<Opportunity> opps = new List<Opportunity>{
            makeOpp('Recon A', a.Id), makeOpp('Recon B', a.Id)
        };
        insert opps;
        for (Opportunity o : opps) {
            o.Migration_Batch_Id__c = 'T-RECON-01';
            o.Migration_Date_Time__c = System.now();
        }
        update opps;

        Test.startTest();
        // 2 processed + 3 exclusions + 1 exception = 6 evaluated. Balances.
        UnificationMigrationReconciliation.Report good =
            UnificationMigrationReconciliation.forRun('T-RECON-01', 6, 3, 1);
        // Same run, but the evaluated total does not account for everything. Must not balance.
        UnificationMigrationReconciliation.Report bad =
            UnificationMigrationReconciliation.forRun('T-RECON-01', 99, 3, 1);
        Test.stopTest();

        System.assertEquals(2, good.opportunitiesCreated, 'It must count what the run actually touched');
        System.assert(good.balances(), 'Processed + exclusions + exceptions equals the evaluated total');
        System.assert(!bad.balances(),
            'An unexplained gap must be reported, not smoothed over - this is the sign-off gate');
        System.assert(bad.render().contains('DOES NOT BALANCE') || bad.render().contains('NO -'),
            'The report must say plainly that it does not reconcile');
        System.assert(good.render().contains('T-RECON-01'), 'The report must name the run');

        UnificationMigrationReconciliation.email(good); // no-op under test, exercised for coverage
    }

    @IsTest
    static void baselineCountsThePopulationBeforeARun() {
        Account a = new Account(Name = 'Baseline Household');
        insert a;
        insert makeOpp('Baseline Opp', a.Id);

        Test.startTest();
        UnificationMigrationReconciliation.Report b =
            UnificationMigrationReconciliation.baseline(2026, 2026);
        Test.stopTest();

        System.assert(b.totalEvaluated >= 1, 'The baseline must see the in-scope population');
        System.assert(b.opportunitiesWithoutProduct >= 1,
            'A brand new Opportunity has no product, and the baseline should say so');
        System.assert(b.opportunitiesWithoutContactRole >= 1,
            'It has no Contact Role either - that is the phase 05 gate');
    }
}
