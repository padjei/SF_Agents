/**
 * Covers the CHC DMR and Case backfills and the Yearly Tracker field move.
 *
 * The assertions that matter: an Account with several Enrollments is only resolved by the coverage
 * year, and the field move takes the most recent year rather than whichever row happened to be read
 * last.
 */
@isTest
private class SupportingObjectBackfillTest {

    private static Account acct(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    private static Enrollment__c enrollment(Id accountId, String year) {
        Enrollment__c e = new Enrollment__c(Account__c = accountId, Coverage_Year__c = year);
        insert e;
        return e;
    }

    private static Integer chcCounter = 0;

    /** CHC DMR requires both Exchange identifiers, so every fixture row gets a distinct pair. */
    private static CHC_DMR__c chc(Id accountId, Date eligibilityBegin) {
        chcCounter++;
        CHC_DMR__c dmr = new CHC_DMR__c(
            Account__c                = accountId,
            Eligibility_Begin_Date__c = eligibilityBegin,
            Exchange_Member_ID__c     = 'EXM-' + chcCounter,
            Exchange_Subscriber_ID__c = 'EXS-' + chcCounter
        );
        insert dmr;
        return dmr;
    }

    private static Yearly_Tracker__c tracker(Id accountId, String year, Decimal count, Datetime resetAt) {
        Yearly_Tracker__c yt = new Yearly_Tracker__c(
            Account__c = accountId, Year__c = year,
            Consecutive_Outbound_Count__c = count, Last_Counter_Reset_Date__c = resetAt);
        insert yt;
        return yt;
    }

    // ------------------------------------------------------------- CHC DMR

    @isTest
    static void chcResolvesByEligibilityYear() {
        Account a = acct('CHC Co');
        Enrollment__c y2025 = enrollment(a.Id, '2025');
        Enrollment__c y2026 = enrollment(a.Id, '2026');
        CHC_DMR__c dmr = chc(a.Id, Date.newInstance(2026, 2, 1));

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-01', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        CHC_DMR__c after = [
            SELECT Enrollment__c, Enrollment_Match_Method__c, Exception_Reason__c, Migration_Batch_Id__c
            FROM CHC_DMR__c WHERE Id = :dmr.Id];
        System.assertEquals(y2026.Id, after.Enrollment__c, 'Eligibility year should pick 2026');
        System.assertNotEquals(y2025.Id, after.Enrollment__c);
        System.assertEquals(SupportingObjectBackfillBatch.M_ACCOUNT_YEAR, after.Enrollment_Match_Method__c);
        System.assertEquals(null, after.Exception_Reason__c);
        System.assertEquals('T-SUP-01', after.Migration_Batch_Id__c);
    }

    @isTest
    static void chcWithNoEligibilityDateCannotChooseBetweenYears() {
        Account a = acct('CHC No Date Co');
        enrollment(a.Id, '2025');
        enrollment(a.Id, '2026');
        CHC_DMR__c dmr = chc(a.Id, null);

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-02', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        CHC_DMR__c after = [SELECT Enrollment__c, Exception_Reason__c FROM CHC_DMR__c WHERE Id = :dmr.Id];
        System.assertEquals(null, after.Enrollment__c);
        System.assertEquals(SupportingObjectBackfillBatch.X_NO_YEAR, after.Exception_Reason__c);
    }

    @isTest
    static void singleEnrollmentNeedsNoYear() {
        Account a = acct('CHC Single Co');
        Enrollment__c only = enrollment(a.Id, '2024');
        CHC_DMR__c dmr = chc(a.Id, null);

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-03', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        System.assertEquals(only.Id,
            [SELECT Enrollment__c FROM CHC_DMR__c WHERE Id = :dmr.Id].Enrollment__c);
    }

    @isTest
    static void accountWithNoEnrollmentIsAnException() {
        Account a = acct('CHC Empty Co');
        CHC_DMR__c dmr = chc(a.Id, Date.newInstance(2026, 1, 1));

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-04', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        System.assertEquals(SupportingObjectBackfillBatch.X_NO_ENROLLMENT,
            [SELECT Exception_Reason__c FROM CHC_DMR__c WHERE Id = :dmr.Id].Exception_Reason__c);
    }

    @isTest
    static void eligibilityYearMatchingNoEnrollmentIsReported() {
        Account a = acct('CHC Wrong Year Co');
        enrollment(a.Id, '2023');
        enrollment(a.Id, '2024');
        CHC_DMR__c dmr = chc(a.Id, Date.newInstance(2026, 5, 5));

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-05', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        System.assertEquals(SupportingObjectBackfillBatch.X_NO_YEAR_MATCH,
            [SELECT Exception_Reason__c FROM CHC_DMR__c WHERE Id = :dmr.Id].Exception_Reason__c);
    }

    @isTest
    static void twoEnrollmentsInTheSameYearAreAmbiguous() {
        Account a = acct('CHC Ambiguous Co');
        enrollment(a.Id, '2026');
        enrollment(a.Id, '2026');
        CHC_DMR__c dmr = chc(a.Id, Date.newInstance(2026, 7, 7));

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-06', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        CHC_DMR__c after = [SELECT Enrollment__c, Exception_Reason__c FROM CHC_DMR__c WHERE Id = :dmr.Id];
        System.assertEquals(null, after.Enrollment__c, 'Two candidates must not be guessed between');
        System.assertEquals(SupportingObjectBackfillBatch.X_AMBIGUOUS, after.Exception_Reason__c);
    }

    // ---------------------------------------------------------------- Case

    @isTest
    static void caseResolvesByCoverageYear() {
        Account a = acct('Case Co');
        enrollment(a.Id, '2025');
        Enrollment__c y2026 = enrollment(a.Id, '2026');
        Case c = new Case(AccountId = a.Id, Status = 'New', Origin = 'Phone', Coverage_Year__c = '2026');
        insert c;

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-07', SupportingObjectBackfillBatch.SupportTarget.CASE_RECORD, false, null), 200);
        Test.stopTest();

        Case after = [SELECT Enrollment__c, Enrollment_Match_Method__c FROM Case WHERE Id = :c.Id];
        System.assertEquals(y2026.Id, after.Enrollment__c,
            'Coverage_Year__c is the viable key - Enrollment_Year__c is populated on 727 rows');
        System.assertEquals(SupportingObjectBackfillBatch.M_ACCOUNT_YEAR, after.Enrollment_Match_Method__c);
    }

    @isTest
    static void caseWithNoAccountIsAnException() {
        Case c = new Case(Status = 'New', Origin = 'Phone');
        insert c;

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-08', SupportingObjectBackfillBatch.SupportTarget.CASE_RECORD, false, null), 200);
        Test.stopTest();

        System.assertEquals(SupportingObjectBackfillBatch.X_NO_ACCOUNT,
            [SELECT Exception_Reason__c FROM Case WHERE Id = :c.Id].Exception_Reason__c);
    }

    @isTest
    static void backfillDryRunWritesNothing() {
        Account a = acct('Case Dry Co');
        enrollment(a.Id, '2026');
        Case c = new Case(AccountId = a.Id, Status = 'New', Origin = 'Phone', Coverage_Year__c = '2026');
        insert c;

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-09', SupportingObjectBackfillBatch.SupportTarget.CASE_RECORD, true, 100), 200);
        Test.stopTest();

        Case after = [SELECT Enrollment__c, Migration_Batch_Id__c FROM Case WHERE Id = :c.Id];
        System.assertEquals(null, after.Enrollment__c, 'A dry run must perform no DML');
        System.assertEquals(null, after.Migration_Batch_Id__c);

        System_Integration_Log__c log = [
            SELECT Error_Message__c FROM System_Integration_Log__c WHERE Related_Record_Id__c = 'T-SUP-09'];
        System.assert(log.Error_Message__c.contains('1 matched'), log.Error_Message__c);
    }

    @isTest
    static void backfillRefusesBadArguments() {
        try {
            new SupportingObjectBackfillBatch(' ', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null);
            System.assert(false, 'A run with no batch id cannot be rolled back');
        } catch (SupportingObjectBackfillBatch.BackfillException ex) {
            System.assert(ex.getMessage().contains('batch id'), ex.getMessage());
        }
        try {
            new SupportingObjectBackfillBatch('T-SUP-10', null, false, null);
            System.assert(false, 'CHC DMR or Case must be specified');
        } catch (SupportingObjectBackfillBatch.BackfillException ex) {
            System.assert(ex.getMessage().contains('CHC DMR or Case'), ex.getMessage());
        }
    }

    // ------------------------------------------------- Yearly Tracker move

    @isTest
    static void mostRecentCoverageYearWinsTheCollapse() {
        Account a = acct('Collapse Co');
        Datetime older = Datetime.newInstance(2024, 1, 1, 9, 0, 0);
        Datetime newer = Datetime.newInstance(2026, 1, 1, 9, 0, 0);
        tracker(a.Id, '2024', 3, older);
        tracker(a.Id, '2026', 11, newer);

        Test.startTest();
        Database.executeBatch(new YearlyTrackerFieldMoveBatch('T-YT-01', false, null), 200);
        Test.stopTest();

        Account after = [
            SELECT Consecutive_Outbound_Count__c, Last_Counter_Reset_Date__c, HH_Referral__c
            FROM Account WHERE Id = :a.Id];
        System.assertEquals(11, after.Consecutive_Outbound_Count__c, '2026 is the most recent year');
        System.assertEquals(newer, after.Last_Counter_Reset_Date__c);
        System.assertEquals(null, after.HH_Referral__c,
            'HH_Referral__c is deliberately not moved - Account already derives one from Contact');

        // Every competing tracker is stamped so rollback can find the whole set, not just the winner.
        System.assertEquals(2,
            [SELECT COUNT() FROM Yearly_Tracker__c WHERE Migration_Batch_Id__c = 'T-YT-01']);
    }

    @isTest
    static void discardedAnswersAreCounted() {
        Account disagreeing = acct('Disagree Co');
        tracker(disagreeing.Id, '2025', 4, Datetime.newInstance(2025, 1, 1, 9, 0, 0));
        tracker(disagreeing.Id, '2026', 9, Datetime.newInstance(2026, 1, 1, 9, 0, 0));

        Account agreeing = acct('Agree Co');
        tracker(agreeing.Id, '2026', 7, Datetime.newInstance(2026, 1, 1, 9, 0, 0));

        Test.startTest();
        Database.executeBatch(new YearlyTrackerFieldMoveBatch('T-YT-02', false, null), 200);
        Test.stopTest();

        System_Integration_Log__c log = [
            SELECT Error_Message__c, Error_Detail__c FROM System_Integration_Log__c
            WHERE Related_Record_Id__c = 'T-YT-02'];
        System.assert(log.Error_Message__c.contains('2 written'), log.Error_Message__c);
        System.assert(log.Error_Detail__c.contains('discarded value: 1'),
            'The Account whose trackers disagreed must be reported: ' + log.Error_Detail__c);
    }

    @isTest
    static void fieldMoveDryRunWritesNothing() {
        Account a = acct('YT Dry Co');
        tracker(a.Id, '2026', 5, Datetime.newInstance(2026, 1, 1, 9, 0, 0));

        Test.startTest();
        Database.executeBatch(new YearlyTrackerFieldMoveBatch('T-YT-03', true, 50), 200);
        Test.stopTest();

        System.assertEquals(null,
            [SELECT Consecutive_Outbound_Count__c FROM Account WHERE Id = :a.Id].Consecutive_Outbound_Count__c);
        System.assertEquals(0,
            [SELECT COUNT() FROM Yearly_Tracker__c WHERE Migration_Batch_Id__c = 'T-YT-03']);
    }

    // -------------------------------------------------------------- rollback

    @isTest
    static void chcBackfillReverses() {
        Account a = acct('CHC Rollback Co');
        enrollment(a.Id, '2026');
        CHC_DMR__c dmr = chc(a.Id, Date.newInstance(2026, 3, 3));

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-R1', SupportingObjectBackfillBatch.SupportTarget.CHC_DMR, false, null), 200);
        Test.stopTest();

        System.assertNotEquals(null,
            [SELECT Enrollment__c FROM CHC_DMR__c WHERE Id = :dmr.Id].Enrollment__c, 'Precondition');

        PolicyBoBRollbackBatch reverser = new PolicyBoBRollbackBatch(
            'T-SUP-R1', PolicyBoBRollbackBatch.Target.CHC_DMR);
        reverser.execute(null, [SELECT Id, Enrollment__c FROM CHC_DMR__c WHERE Migration_Batch_Id__c = 'T-SUP-R1']);
        reverser.finish(null);

        CHC_DMR__c after = [
            SELECT Enrollment__c, Enrollment_Match_Method__c, Migration_Batch_Id__c
            FROM CHC_DMR__c WHERE Id = :dmr.Id];
        System.assertEquals(null, after.Enrollment__c);
        System.assertEquals(null, after.Enrollment_Match_Method__c);
        System.assertEquals(null, after.Migration_Batch_Id__c, 'The row is eligible again');
    }

    @isTest
    static void caseBackfillReverses() {
        Account a = acct('Case Rollback Co');
        enrollment(a.Id, '2026');
        Case c = new Case(AccountId = a.Id, Status = 'New', Origin = 'Phone', Coverage_Year__c = '2026');
        insert c;

        Test.startTest();
        Database.executeBatch(new SupportingObjectBackfillBatch(
            'T-SUP-R2', SupportingObjectBackfillBatch.SupportTarget.CASE_RECORD, false, null), 200);
        Test.stopTest();

        System.assertNotEquals(null, [SELECT Enrollment__c FROM Case WHERE Id = :c.Id].Enrollment__c);

        PolicyBoBRollbackBatch reverser = new PolicyBoBRollbackBatch(
            'T-SUP-R2', PolicyBoBRollbackBatch.Target.CASE_RECORD);
        reverser.execute(null, [SELECT Id, Enrollment__c FROM Case WHERE Migration_Batch_Id__c = 'T-SUP-R2']);
        reverser.finish(null);

        Case after = [SELECT Enrollment__c, Migration_Batch_Id__c FROM Case WHERE Id = :c.Id];
        System.assertEquals(null, after.Enrollment__c);
        System.assertEquals(null, after.Migration_Batch_Id__c);
    }

    @isTest
    static void fieldMoveReversesThroughTheStampBackToAccount() {
        Account a = acct('YT Rollback Co');
        tracker(a.Id, '2026', 8, Datetime.newInstance(2026, 1, 1, 9, 0, 0));

        Test.startTest();
        Database.executeBatch(new YearlyTrackerFieldMoveBatch('T-YT-R1', false, null), 200);
        Test.stopTest();

        System.assertEquals(8,
            [SELECT Consecutive_Outbound_Count__c FROM Account WHERE Id = :a.Id].Consecutive_Outbound_Count__c,
            'Precondition: the move happened');

        // The move wrote to Account, so reversal follows the tracker stamp back to the destination.
        PolicyBoBRollbackBatch reverser = new PolicyBoBRollbackBatch(
            'T-YT-R1', PolicyBoBRollbackBatch.Target.YEARLY_TRACKER);
        reverser.execute(null, [
            SELECT Id, Account__c FROM Yearly_Tracker__c WHERE Migration_Batch_Id__c = 'T-YT-R1']);
        reverser.finish(null);

        Account after = [
            SELECT Consecutive_Outbound_Count__c, Last_Counter_Reset_Date__c FROM Account WHERE Id = :a.Id];
        System.assertEquals(null, after.Consecutive_Outbound_Count__c);
        System.assertEquals(null, after.Last_Counter_Reset_Date__c);
        System.assertEquals(0,
            [SELECT COUNT() FROM Yearly_Tracker__c WHERE Migration_Batch_Id__c = 'T-YT-R1'],
            'Trackers are released so the move can be re-run');
    }

    @isTest
    static void fieldMoveRefusesAnUnscopedRun() {
        try {
            new YearlyTrackerFieldMoveBatch(null, false, null);
            System.assert(false, 'A run with no batch id cannot be rolled back');
        } catch (YearlyTrackerFieldMoveBatch.FieldMoveException ex) {
            System.assert(ex.getMessage().contains('batch id'), ex.getMessage());
        }
    }
}
