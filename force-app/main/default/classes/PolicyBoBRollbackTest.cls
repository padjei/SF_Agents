/**
 * Covers the reversal layer: the activity re-parent, the four rollback targets, and reconciliation.
 *
 * The test that matters most is the round trip - re-parent a Task, roll it back, and prove the
 * original WhatId came back. Everything else in this class supports that one assertion.
 */
@isTest
private class PolicyBoBRollbackTest {

    private static Carrier__c sharedCarrier;

    private static Id carrierId() {
        if (sharedCarrier == null) {
            sharedCarrier = new Carrier__c(Name = 'Test Carrier', Category__c = 'Other');
            insert sharedCarrier;
        }
        return sharedCarrier.Id;
    }

    private static Account acct(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    /** Type must agree with the Carrier's category or a validation rule rejects the insert. */
    private static Opportunity opp(Id accountId, String name) {
        Opportunity o = new Opportunity(
            Name                      = name,
            AccountId                 = accountId,
            StageName                 = 'Prospecting',
            CloseDate                 = Date.today().addDays(30),
            Type                      = 'Other',
            Opportunity_Sub_Type__c   = 'Other',
            Carrier_Lookup__c         = carrierId()
        );
        insert o;
        return o;
    }

    private static Enrollment__c enrollment(Id accountId, String year, Id oppId) {
        Enrollment__c e = new Enrollment__c(
            Account__c = accountId, Coverage_Year__c = year, Opportunity__c = oppId);
        insert e;
        return e;
    }

    private static Task taskOn(Id whatId, String subject) {
        Task t = new Task(Subject = subject, WhatId = whatId, Status = 'Completed', Priority = 'Normal');
        insert t;
        return t;
    }

    private static Task reloadTask(Id taskId) {
        return [SELECT Id, WhatId, Original_WhatId__c, Migration_Batch_Id__c FROM Task WHERE Id = :taskId];
    }

    // ------------------------------------------------- activity re-parenting

    @isTest
    static void taskMovesToTheSingleResolvedEnrollment() {
        Account a = acct('Reparent Co');
        Opportunity o = opp(a.Id, 'Reparent Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Task t = taskOn(o.Id, 'Called the member');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-01', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(e.Id, after.WhatId, 'Task should now hang off the Enrollment');
        System.assertEquals(String.valueOf(o.Id), after.Original_WhatId__c,
            'The Opportunity it came from is the only copy that exists');
        System.assertEquals('T-ACT-01', after.Migration_Batch_Id__c);
    }

    @isTest
    static void taskStaysPutWhenTheOpportunityReachesNoEnrollment() {
        Account a = acct('Nowhere Co');
        Opportunity o = opp(a.Id, 'Unconnected Sale');
        Task t = taskOn(o.Id, 'Left a voicemail');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-02', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(o.Id, after.WhatId, '7,961 of 11,110 Tasks have nowhere to go');
        System.assertEquals(null, after.Original_WhatId__c);
        System.assertEquals(null, after.Migration_Batch_Id__c);
    }

    @isTest
    static void taskStaysPutWhenTheOpportunityCarriesTwoEnrollments() {
        Account a = acct('Ambiguous Co');
        Opportunity o = opp(a.Id, 'Two Enrollment Sale');
        enrollment(a.Id, '2025', o.Id);
        enrollment(a.Id, '2026', o.Id);
        Task t = taskOn(o.Id, 'Discussed both years');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-03', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(o.Id, after.WhatId,
            'Choosing one Enrollment would attach the history to the wrong coverage year');
        System.assertEquals(null, after.Migration_Batch_Id__c);
    }

    @isTest
    static void reparentDryRunWritesNothing() {
        Account a = acct('Reparent Dry Co');
        Opportunity o = opp(a.Id, 'Dry Sale');
        enrollment(a.Id, '2026', o.Id);
        Task t = taskOn(o.Id, 'Dry run call');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-04', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, true, 50), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(o.Id, after.WhatId, 'A dry run must not move anything');
        System.assertEquals(null, after.Migration_Batch_Id__c);

        System_Integration_Log__c log = [
            SELECT Operation__c, Error_Detail__c FROM System_Integration_Log__c
            WHERE Related_Record_Id__c = 'T-ACT-04'
        ];
        System.assert(log.Operation__c.contains('dry run'), log.Operation__c);
        System.assert(log.Error_Detail__c.contains('Re-parented              : 1'), log.Error_Detail__c);
    }

    @isTest
    static void alreadyMovedActivityIsOutOfScope() {
        Account a = acct('Rerun Co');
        Opportunity o = opp(a.Id, 'Rerun Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Task t = taskOn(o.Id, 'Already moved');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-05', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(e.Id, after.WhatId);
        System.assertEquals('T-ACT-05', after.Migration_Batch_Id__c, 'The first run owns this row');
        System.assertEquals(String.valueOf(o.Id), after.Original_WhatId__c);

        // A second run must find nothing to do. Asserting the scope filter directly rather than
        // enqueuing another batch, which would not execute after Test.stopTest().
        System.assertEquals(0, Database.countQuery(
            'SELECT COUNT() FROM Task WHERE What.Type = \'Opportunity\''
          + ' AND Migration_Batch_Id__c = null AND Original_WhatId__c = null'),
            'An already-moved activity must be out of scope so the batch is safe to re-run');
    }

    @isTest
    static void eventReparentIsSupportedEvenWithNoVolume() {
        Account a = acct('Event Co');
        Opportunity o = opp(a.Id, 'Event Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Event ev = new Event(Subject = 'Enrollment appointment', WhatId = o.Id,
            StartDateTime = Datetime.now(), DurationInMinutes = 30);
        insert ev;

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-ACT-06', ActivityReparentBatch.ActivityKind.EVENT_ACTIVITY, false, null), 200);
        Test.stopTest();

        Event after = [SELECT WhatId, Original_WhatId__c FROM Event WHERE Id = :ev.Id];
        System.assertEquals(e.Id, after.WhatId);
        System.assertEquals(String.valueOf(o.Id), after.Original_WhatId__c);
    }

    // ------------------------------------------------------------- roll back

    @isTest
    static void activityRoundTripRestoresTheOriginalParent() {
        Account a = acct('Round Trip Co');
        Opportunity o = opp(a.Id, 'Round Trip Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Task t = taskOn(o.Id, 'Round trip call');

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-RT-01', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null), 200);
        Test.stopTest();

        System.assertEquals(e.Id, reloadTask(t.Id).WhatId, 'Precondition: the move happened');

        // Only one batch chain runs per Test.stopTest(), so the reversal is driven directly - over
        // the forward run's own output, which is the coupling worth testing.
        PolicyBoBRollbackBatch reverser = new PolicyBoBRollbackBatch(
            'T-RT-01', PolicyBoBRollbackBatch.Target.TASK_ACTIVITY);
        List<Task> scope = [
            SELECT Id, WhatId, Original_WhatId__c FROM Task WHERE Migration_Batch_Id__c = 'T-RT-01'];
        System.assertEquals(1, scope.size(), 'The forward run should have stamped exactly one Task');
        reverser.execute(null, scope);
        reverser.finish(null);

        Task after = reloadTask(t.Id);
        System.assertEquals(o.Id, after.WhatId, 'The Opportunity must come back');
        System.assertEquals(null, after.Original_WhatId__c);
        System.assertEquals(null, after.Migration_Batch_Id__c, 'The row is eligible again');
    }

    @isTest
    static void rollbackRefusesAnActivityWithNoRecordedOriginal() {
        Account a = acct('Broken Stamp Co');
        Opportunity o = opp(a.Id, 'Broken Sale');
        Task t = taskOn(o.Id, 'Stamped but no original');
        // Simulates a forward run that stamped the batch id without capturing the original.
        update new Task(Id = t.Id, Migration_Batch_Id__c = 'T-RT-02');

        Test.startTest();
        Database.executeBatch(new PolicyBoBRollbackBatch('T-RT-02', PolicyBoBRollbackBatch.Target.TASK_ACTIVITY), 200);
        Test.stopTest();

        Task after = reloadTask(t.Id);
        System.assertEquals(o.Id, after.WhatId, 'Nulling WhatId to "undo" would destroy the relationship');
        System.assertEquals('T-RT-02', after.Migration_Batch_Id__c, 'Left stamped so it is visible as a problem');

        System_Integration_Log__c log = [
            SELECT Error_Detail__c, Status__c FROM System_Integration_Log__c
            WHERE Related_Record_Id__c = 'T-RT-02'
        ];
        System.assertEquals('Completed with errors', log.Status__c);
        System.assert(log.Error_Detail__c.contains('Refused (no original)  : 1'), log.Error_Detail__c);
    }

    @isTest
    static void rollbackClearsBookOfBusinessAndPolicyLinks() {
        Account a = acct('Clear Links Co');
        Enrollment__c e = enrollment(a.Id, '2026', null);
        Policy__c p = new Policy__c(Name = 'POL-CLEAR', Enrollment__c = e.Id,
            Enrollment_Match_Method__c = 'Inherited from Book of Business',
            Migration_Batch_Id__c = 'T-RT-03', Migration_Date_Time__c = System.now());
        insert p;
        Book_of_Business__c b = new Book_of_Business__c(
            Carrier__c = carrierId(), Policy_Number__c = 'POL-CLEAR', Enrollment__c = e.Id,
            Enrollment_Match_Method__c = 'Policy Number',
            Migration_Batch_Id__c = 'T-RT-03', Migration_Date_Time__c = System.now());
        insert b;

        Test.startTest();
        Database.executeBatch(
            new PolicyBoBRollbackBatch('T-RT-03', PolicyBoBRollbackBatch.Target.BOOK_OF_BUSINESS), 200);
        Database.executeBatch(
            new PolicyBoBRollbackBatch('T-RT-03', PolicyBoBRollbackBatch.Target.POLICY), 200);
        Test.stopTest();

        Book_of_Business__c bAfter = [
            SELECT Enrollment__c, Enrollment_Match_Method__c, Migration_Batch_Id__c, Migration_Date_Time__c
            FROM Book_of_Business__c WHERE Id = :b.Id];
        System.assertEquals(null, bAfter.Enrollment__c);
        System.assertEquals(null, bAfter.Enrollment_Match_Method__c);
        System.assertEquals(null, bAfter.Migration_Batch_Id__c);
        System.assertEquals(null, bAfter.Migration_Date_Time__c);

        Policy__c pAfter = [
            SELECT Enrollment__c, Enrollment_Match_Method__c, Migration_Batch_Id__c
            FROM Policy__c WHERE Id = :p.Id];
        System.assertEquals(null, pAfter.Enrollment__c);
        System.assertEquals(null, pAfter.Migration_Batch_Id__c);
    }

    @isTest
    static void rollbackLeavesOtherRunsAlone() {
        Account a = acct('Scoped Co');
        Enrollment__c e = enrollment(a.Id, '2026', null);
        Book_of_Business__c mine = new Book_of_Business__c(Carrier__c = carrierId(), Enrollment__c = e.Id,
            Migration_Batch_Id__c = 'T-RT-04-MINE');
        Book_of_Business__c theirs = new Book_of_Business__c(Carrier__c = carrierId(), Enrollment__c = e.Id,
            Migration_Batch_Id__c = 'T-RT-04-THEIRS');
        insert new List<Book_of_Business__c>{ mine, theirs };

        Test.startTest();
        Database.executeBatch(
            new PolicyBoBRollbackBatch('T-RT-04-MINE', PolicyBoBRollbackBatch.Target.BOOK_OF_BUSINESS), 200);
        Test.stopTest();

        System.assertEquals(null,
            [SELECT Enrollment__c FROM Book_of_Business__c WHERE Id = :mine.Id].Enrollment__c);
        System.assertEquals(e.Id,
            [SELECT Enrollment__c FROM Book_of_Business__c WHERE Id = :theirs.Id].Enrollment__c,
            'Another run must be untouched');
    }

    @isTest
    static void rollbackOfEventTarget() {
        Account a = acct('Event Rollback Co');
        Opportunity o = opp(a.Id, 'Event Rollback Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Event ev = new Event(Subject = 'Appt', WhatId = o.Id,
            StartDateTime = Datetime.now(), DurationInMinutes = 30);
        insert ev;

        Test.startTest();
        Database.executeBatch(
            new ActivityReparentBatch('T-RT-05', ActivityReparentBatch.ActivityKind.EVENT_ACTIVITY, false, null), 200);
        Test.stopTest();

        System.assertEquals(e.Id, [SELECT WhatId FROM Event WHERE Id = :ev.Id].WhatId);

        PolicyBoBRollbackBatch reverser = new PolicyBoBRollbackBatch(
            'T-RT-05', PolicyBoBRollbackBatch.Target.EVENT_ACTIVITY);
        reverser.execute(null, [
            SELECT Id, WhatId, Original_WhatId__c FROM Event WHERE Migration_Batch_Id__c = 'T-RT-05']);
        reverser.finish(null);

        System.assertEquals(o.Id, [SELECT WhatId FROM Event WHERE Id = :ev.Id].WhatId);
    }

    @isTest
    static void unscopedRollbackIsRefused() {
        try {
            new PolicyBoBRollbackBatch(null, PolicyBoBRollbackBatch.Target.POLICY);
            System.assert(false, 'Rollback must not run without a batch id');
        } catch (PolicyBoBRollbackBatch.RollbackException ex) {
            System.assert(ex.getMessage().contains('unscoped'), ex.getMessage());
        }
        try {
            new PolicyBoBRollbackBatch('T-RT-06', null);
            System.assert(false, 'Rollback must know which object to reverse');
        } catch (PolicyBoBRollbackBatch.RollbackException ex) {
            System.assert(ex.getMessage().contains('target'), ex.getMessage());
        }
    }

    @isTest
    static void reparentRefusesBadArguments() {
        try {
            new ActivityReparentBatch(' ', ActivityReparentBatch.ActivityKind.TASK_ACTIVITY, false, null);
            System.assert(false, 'A run with no batch id cannot be rolled back');
        } catch (ActivityReparentBatch.ReparentException ex) {
            System.assert(ex.getMessage().contains('batch id'), ex.getMessage());
        }
        try {
            new ActivityReparentBatch('T-ACT-07', null, false, null);
            System.assert(false, 'Task or Event must be specified');
        } catch (ActivityReparentBatch.ReparentException ex) {
            System.assert(ex.getMessage().contains('Task or Event'), ex.getMessage());
        }
    }

    // -------------------------------------------------------- reconciliation

    @isTest
    static void snapshotCountsBothObjectsAndActivities() {
        Account a = acct('Recon Co');
        Opportunity o = opp(a.Id, 'Recon Sale');
        Enrollment__c e = enrollment(a.Id, '2026', o.Id);
        Policy__c linked = new Policy__c(Name = 'POL-RECON-A', Enrollment__c = e.Id,
            Migration_Batch_Id__c = 'T-REC-01');
        Policy__c orphan = new Policy__c(Name = 'POL-RECON-B');
        insert new List<Policy__c>{ linked, orphan };
        insert new Book_of_Business__c(Carrier__c = carrierId(), Enrollment__c = e.Id,
            Policy__c = linked.Id, Enrollment_Match_Method__c = 'Policy Number',
            Migration_Batch_Id__c = 'T-REC-01');
        insert new Book_of_Business__c(Carrier__c = carrierId(),
            Exception_Reason__c = 'No Contact Match', Enrollment_Match_Method__c = 'Unmatched',
            Migration_Batch_Id__c = 'T-REC-01');
        taskOn(o.Id, 'Recon call');

        Test.startTest();
        Map<String, Integer> counts = PolicyBoBReconciliation.snapshot('T-REC-01');
        Id logId = PolicyBoBReconciliation.logSnapshot('post-migration', 'T-REC-01');
        Test.stopTest();

        System.assertEquals(2, counts.get('bob_total'));
        System.assertEquals(1, counts.get('bob_linked'));
        System.assertEquals(1, counts.get('bob_unmatched'));
        System.assertEquals(2, counts.get('policy_total'));
        System.assertEquals(1, counts.get('policy_linked'));
        System.assertEquals(1, counts.get('policy_orphan'));
        System.assertEquals(1, counts.get('task_on_opportunity'));
        System.assertEquals(2, counts.get('bob_this_run'));
        System.assertNotEquals(null, logId);

        // orphan is referenced by no Book of Business row, so it can never be linked by any rule.
        System.assertEquals(1, PolicyBoBReconciliation.countPolicyWithNoParent());

        Map<String, Integer> methods = PolicyBoBReconciliation.methodDistribution(
            'Book_of_Business__c', 'T-REC-01');
        System.assertEquals(1, methods.get('Policy Number'));
        System.assertEquals(1, methods.get('Unmatched'));

        Map<String, Integer> reasons = PolicyBoBReconciliation.exceptionDistribution(
            'Book_of_Business__c', 'T-REC-01');
        System.assertEquals(1, reasons.get('No Contact Match'));
    }

    @isTest
    static void baselineSnapshotNeedsNoBatchId() {
        Test.startTest();
        Map<String, Integer> counts = PolicyBoBReconciliation.snapshot(null);
        PolicyBoBReconciliation.logSnapshot('pre-migration', null);
        Test.stopTest();

        System.assertEquals(false, counts.containsKey('bob_this_run'),
            'A baseline predates any run, so per-run figures do not apply');
        System.assertEquals(0, counts.get('bob_total'));
        System.assertEquals(1, [SELECT COUNT() FROM System_Integration_Log__c
                                WHERE Related_Record_Id__c = 'BASELINE']);
    }
}
