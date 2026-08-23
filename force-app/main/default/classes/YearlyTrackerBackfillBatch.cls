/**
 * Brings the existing 265,931 Yearly Trackers up to the new relationship model.
 *
 * Deliberately does no derivation of its own. It touches each row and lets
 * Yearly_Tracker - Before Save populate Contact__c, Application__c and Yearly_Tracker_Key__c, so
 * there is exactly one definition of how those are derived. A second copy in Apex would drift from
 * the flow the moment either changed.
 *
 * Record-triggered flows are bulkified across the trigger set, so the flow's two Get Records
 * elements resolve as two queries per chunk rather than two per row.
 *
 * Run the duplicate resolver first. Touching a row that shares an Account and Year with another
 * fails on the unique key, which is correct but noisy - and the resolver exists to clear it.
 */
public without sharing class YearlyTrackerBackfillBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Boolean onlyUnstamped;
    private final Integer recordLimit;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer duplicateKeyFailures = 0;

    public YearlyTrackerBackfillBatch(String batchId, Boolean onlyUnstamped, Integer recordLimit) {
        if (String.isBlank(batchId)) {
            throw new BackfillException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.onlyUnstamped = (onlyUnstamped != false);
        this.recordLimit = recordLimit;
        this.summary = new UnificationMigrationUtils.Summary('Yearly Tracker backfill', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String soql = 'SELECT Id FROM Yearly_Tracker__c';
        if (onlyUnstamped) {
            soql += ' WHERE Yearly_Tracker_Key__c = null';
        }
        soql += ' ORDER BY Id';
        if (recordLimit != null && recordLimit > 0) {
            soql += ' LIMIT ' + String.valueOf(recordLimit);
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<Yearly_Tracker__c> scope) {
        summary.processed += scope.size();

        // An empty update is enough - the before-save flow does the work on the way through.
        List<Yearly_Tracker__c> touched = new List<Yearly_Tracker__c>();
        for (Yearly_Tracker__c yt : scope) {
            touched.add(new Yearly_Tracker__c(Id = yt.Id));
        }

        Database.SaveResult[] results = Database.update(touched, false);
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                summary.succeeded++;
                continue;
            }
            String message = results[i].getErrors()[0].getMessage();
            if (results[i].getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                // Left for the resolver rather than reported as a defect.
                duplicateKeyFailures++;
            }
            summary.recordError(touched[i].Id, message);
        }
    }

    public void finish(Database.BatchableContext bc) {
        Database.insert(new System_Integration_Log__c(
            Integration_Name__c  = 'Yearly Tracker relationships',
            Operation__c         = 'Relationship backfill',
            Related_Object__c    = 'Yearly_Tracker__c',
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' processed, ' + summary.succeeded
                                 + ' stamped, ' + summary.failed + ' failed',
            Error_Detail__c      = 'Batch id: ' + batchId
                                 + '\nDuplicate key failures : ' + duplicateKeyFailures
                                 + '\n\n' + summary.render()
        ), false);
        UnificationMigrationUtils.report(summary);
    }

    public class BackfillException extends Exception {}
}
