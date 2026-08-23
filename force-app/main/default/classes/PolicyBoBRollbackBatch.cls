/**
 * Reverses a Policy and Book of Business realignment run, identified by its batch id.
 *
 * Built and tested before the live run rather than after it. Four targets, because the run touches
 * four objects and each has to be reversed on its own terms:
 *
 *   BOOK_OF_BUSINESS / POLICY        - the run set a lookup that was null. Reversal nulls it again.
 *   TASK_ACTIVITY / EVENT_ACTIVITY   - the run OVERWROTE WhatId in place. Reversal reads the original
 *                                      back out of Original_WhatId__c, the only copy that exists.
 *
 * An activity carrying the batch id but no Original_WhatId__c is refused, not repaired. Nulling its
 * WhatId to "undo" the move would destroy the relationship the reversal exists to protect, and a
 * blank original means the forward run did not record where the activity came from - which is a bug
 * to investigate, not a row to guess at.
 *
 * Rows that arrived already linked are never in scope: the forward run leaves them unstamped, so
 * they cannot match a batch id.
 */
public without sharing class PolicyBoBRollbackBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    public enum Target {
        BOOK_OF_BUSINESS, POLICY, TASK_ACTIVITY, EVENT_ACTIVITY,
        CHC_DMR, CASE_RECORD, YEARLY_TRACKER
    }

    private final String batchId;

    // Named selectedTarget, not target: Apex is case insensitive, so a field called target shadows
    // the Target type and every Target.VALUE reference fails to compile.
    private final Target selectedTarget;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer relationshipsRestored = 0;

    @TestVisible
    private Integer refusedMissingOriginal = 0;

    public PolicyBoBRollbackBatch(String batchId, Target requestedTarget) {
        if (String.isBlank(batchId)) {
            throw new RollbackException('A batch id is required - rollback will not run unscoped.');
        }
        if (requestedTarget == null) {
            throw new RollbackException('A target object is required.');
        }
        this.batchId = batchId;
        this.selectedTarget = requestedTarget;
        this.summary = new UnificationMigrationUtils.Summary(
            'Rollback - ' + requestedTarget.name(), batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String bid = batchId;
        switch on selectedTarget {
            when BOOK_OF_BUSINESS {
                return Database.getQueryLocator([
                    SELECT Id, Enrollment__c FROM Book_of_Business__c WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when POLICY {
                return Database.getQueryLocator([
                    SELECT Id, Enrollment__c FROM Policy__c WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when CHC_DMR {
                return Database.getQueryLocator([
                    SELECT Id, Enrollment__c FROM CHC_DMR__c WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when CASE_RECORD {
                return Database.getQueryLocator([
                    SELECT Id, Enrollment__c FROM Case WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when YEARLY_TRACKER {
                return Database.getQueryLocator([
                    SELECT Id, Account__c FROM Yearly_Tracker__c WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when TASK_ACTIVITY {
                return Database.getQueryLocator([
                    SELECT Id, WhatId, Original_WhatId__c FROM Task WHERE Migration_Batch_Id__c = :bid
                ]);
            }
            when else {
                return Database.getQueryLocator([
                    SELECT Id, WhatId, Original_WhatId__c FROM Event WHERE Migration_Batch_Id__c = :bid
                ]);
            }
        }
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        summary.processed += scope.size();

        if (selectedTarget == Target.YEARLY_TRACKER) {
            reverseFieldMove(scope);
            return;
        }

        List<SObject> toUpdate = (selectedTarget == Target.TASK_ACTIVITY || selectedTarget == Target.EVENT_ACTIVITY)
            ? restoreActivities(scope)
            : clearLinks(scope);

        if (toUpdate.isEmpty()) {
            return;
        }
        Database.SaveResult[] results = Database.update(toUpdate, false);
        UnificationMigrationUtils.tally(results, toUpdate, summary);
    }

    /**
     * The Yearly Tracker field move wrote to Account, not to the tracker, so reversal has to follow
     * the stamp back to the destination.
     *
     * Nulling the Account fields outright is safe only because they were created empty by this
     * project and nothing else writes them - anything in them came from the move. If that ever stops
     * being true this needs a captured previous value, the way the activity re-parent has one.
     */
    private void reverseFieldMove(List<SObject> scope) {
        Set<Id> accountIds = new Set<Id>();
        List<Yearly_Tracker__c> trackers = new List<Yearly_Tracker__c>();
        for (SObject row : scope) {
            Id acctId = (Id) row.get('Account__c');
            if (acctId != null) {
                accountIds.add(acctId);
            }
            Yearly_Tracker__c cleared = new Yearly_Tracker__c(Id = (Id) row.get('Id'));
            cleared.Migration_Batch_Id__c = null;
            cleared.Migration_Date_Time__c = null;
            trackers.add(cleared);
        }

        List<Account> accounts = new List<Account>();
        for (Id acctId : accountIds) {
            accounts.add(new Account(
                Id = acctId, Consecutive_Outbound_Count__c = null, Last_Counter_Reset_Date__c = null));
        }

        if (!accounts.isEmpty()) {
            Database.SaveResult[] results = Database.update(accounts, false);
            UnificationMigrationUtils.tally(results, accounts, summary);
            relationshipsRestored += accounts.size();
        }
        if (!trackers.isEmpty()) {
            Database.update(trackers, false);
        }
    }

    /** Book of Business and Policy: put the lookup and every marker back to null. */
    private List<SObject> clearLinks(List<SObject> scope) {
        List<SObject> toUpdate = new List<SObject>();
        for (SObject row : scope) {
            SObject blank = row.getSObjectType().newSObject(row.Id);
            blank.put('Enrollment__c', null);
            blank.put('Enrollment_Match_Method__c', null);
            blank.put('Exception_Reason__c', null);
            blank.put('Migration_Batch_Id__c', null);
            blank.put('Migration_Date_Time__c', null);
            toUpdate.add(blank);
        }
        return toUpdate;
    }

    /** Task and Event: WhatId was overwritten, so the original has to be read back. */
    private List<SObject> restoreActivities(List<SObject> scope) {
        List<SObject> toUpdate = new List<SObject>();
        for (SObject row : scope) {
            String original = (String) row.get('Original_WhatId__c');
            if (String.isBlank(original)) {
                // Refused deliberately. See the class comment.
                refusedMissingOriginal++;
                summary.recordError((Id) row.get('Id'),
                    'Stamped with this batch id but Original_WhatId__c is blank - refusing to null WhatId.');
                continue;
            }
            SObject restored = row.getSObjectType().newSObject((Id) row.get('Id'));
            restored.put('WhatId', Id.valueOf(original));
            restored.put('Original_WhatId__c', null);
            restored.put('Migration_Batch_Id__c', null);
            toUpdate.add(restored);
            relationshipsRestored++;
        }
        return toUpdate;
    }

    public void finish(Database.BatchableContext bc) {
        System_Integration_Log__c log = new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = 'Rollback - ' + selectedTarget.name(),
            Related_Object__c    = selectedTarget.name(),
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' processed, ' + summary.succeeded + ' reversed, '
                                 + summary.failed + ' refused',
            Error_Detail__c      = 'Batch id: ' + batchId
                                 + '\nRelationships restored : ' + relationshipsRestored
                                 + '\nRefused (no original)  : ' + refusedMissingOriginal
                                 + '\n\n' + summary.render()
        );
        Database.insert(log, false);
        UnificationMigrationUtils.report(summary);
    }

    public class RollbackException extends Exception {}
}
