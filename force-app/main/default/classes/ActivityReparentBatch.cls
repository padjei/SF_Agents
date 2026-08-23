/**
 * Moves Task and Event activity history from the sales Opportunity to the Enrollment that issued the
 * coverage, where - and only where - the Opportunity resolves to exactly one Enrollment.
 *
 * This is the destructive step in the realignment. WhatId is a single polymorphic field, so writing
 * the Enrollment onto it erases the only record of where the activity used to hang. The original is
 * therefore captured in Original_WhatId__c in the SAME update statement, never as a follow-up: a
 * two-statement version that failed between them would leave activities re-parented with no way back.
 *
 * Measured in Production: 11,110 Tasks hang off an Opportunity and 3,149 of them (28.4%) belong to an
 * Opportunity that reaches an Enrollment. The other 7,961 stay where they are - there is nowhere to
 * move them to. Events have zero volume, but the object is supported because the fields exist on
 * Activity and new Events would otherwise be missed.
 *
 * Run with the Task and Event automation suppressed, and reactivate afterwards. Re-parenting fires
 * anything that rolls up or reacts to activity relationships.
 */
public without sharing class ActivityReparentBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    // Suffixed because Apex is case insensitive: a bare TASK collides with the Task sObject.
    public enum ActivityKind { TASK_ACTIVITY, EVENT_ACTIVITY }

    private final String batchId;
    private final ActivityKind kind;
    private final Boolean dryRun;
    private final Integer recordLimit;
    private final Datetime runAt;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer reparented = 0;

    @TestVisible
    private Integer noEnrollment = 0;

    @TestVisible
    private Integer ambiguous = 0;

    public ActivityReparentBatch(String batchId, ActivityKind kind, Boolean dryRun, Integer recordLimit) {
        if (String.isBlank(batchId)) {
            throw new ReparentException('A batch id is required - it is the only handle rollback has.');
        }
        if (kind == null) {
            throw new ReparentException('Task or Event must be specified.');
        }
        this.batchId = batchId;
        this.kind = kind;
        this.dryRun = (dryRun == true);
        this.recordLimit = recordLimit;
        this.runAt = System.now();
        this.summary = new UnificationMigrationUtils.Summary(
            'Activity re-parent - ' + kind.name() + (this.dryRun ? ' (dry run)' : ''), batchId);
    }

    /**
     * Original_WhatId__c = null keeps an already-moved activity out of scope, so the batch is safe to
     * re-run. What.Type does the Opportunity filter in the database rather than in memory, which
     * matters when the object holds far more rows than the 11,110 in scope.
     */
    public Database.QueryLocator start(Database.BatchableContext bc) {
        String soql = 'SELECT Id, WhatId, Original_WhatId__c FROM '
            + (kind == ActivityKind.TASK_ACTIVITY ? 'Task' : 'Event')
            + ' WHERE What.Type = \'Opportunity\''
            + '   AND Migration_Batch_Id__c = null'
            + '   AND Original_WhatId__c = null'
            + ' ORDER BY Id';
        if (recordLimit != null && recordLimit > 0) {
            soql += ' LIMIT ' + String.valueOf(recordLimit);
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        Set<Id> opportunityIds = new Set<Id>();
        for (SObject row : scope) {
            opportunityIds.add((Id) row.get('WhatId'));
        }

        // One Opportunity can legitimately carry more than one Enrollment, so collect them all and
        // only move where the answer is unambiguous.
        Map<Id, List<Id>> enrollmentsByOpportunity = new Map<Id, List<Id>>();
        for (Enrollment__c e : [
            SELECT Id, Opportunity__c FROM Enrollment__c WHERE Opportunity__c IN :opportunityIds
        ]) {
            if (!enrollmentsByOpportunity.containsKey(e.Opportunity__c)) {
                enrollmentsByOpportunity.put(e.Opportunity__c, new List<Id>());
            }
            enrollmentsByOpportunity.get(e.Opportunity__c).add(e.Id);
        }

        List<SObject> toUpdate = new List<SObject>();
        for (SObject row : scope) {
            summary.processed++;
            Id currentWhatId = (Id) row.get('WhatId');
            List<Id> candidates = enrollmentsByOpportunity.get(currentWhatId);

            if (candidates == null || candidates.isEmpty()) {
                noEnrollment++;
                summary.skipped++;
                continue;
            }
            if (candidates.size() > 1) {
                // Picking one would attach the history to somebody's wrong coverage year.
                ambiguous++;
                summary.skipped++;
                continue;
            }

            SObject moved = row.getSObjectType().newSObject((Id) row.get('Id'));
            // Both writes in one statement. The original must never be recorded separately.
            moved.put('Original_WhatId__c', String.valueOf(currentWhatId));
            moved.put('WhatId', candidates[0]);
            moved.put('Migration_Batch_Id__c', batchId);
            toUpdate.add(moved);
            reparented++;
        }

        if (dryRun) {
            summary.succeeded += toUpdate.size();
            return;
        }
        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(toUpdate, false);
            UnificationMigrationUtils.tally(results, toUpdate, summary);
        }
    }

    public void finish(Database.BatchableContext bc) {
        System_Integration_Log__c log = new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = 'Activity re-parent - ' + kind.name() + (dryRun ? ' (dry run)' : ''),
            Related_Object__c    = kind.name(),
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' processed, ' + reparented + ' re-parented, '
                                 + summary.skipped + ' left in place, ' + summary.failed + ' failed',
            Error_Detail__c      = 'Batch id: ' + batchId
                                 + '\nRe-parented              : ' + reparented
                                 + '\nNo Enrollment to move to : ' + noEnrollment
                                 + '\nAmbiguous (many)         : ' + ambiguous
                                 + '\n\n' + summary.render()
        );
        Database.insert(log, false);
        UnificationMigrationUtils.report(summary);
    }

    public class ReparentException extends Exception {}
}
