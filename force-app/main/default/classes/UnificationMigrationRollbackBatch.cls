/**
 * Reverses a migration run, identified by its batch id.
 *
 * Two modes, because the phases divide into two kinds of change:
 *   DELETE_CREATED - the phase inserted rows (Applications, line items, Enrollments, Opportunities).
 *                    They carry the batch id, so they can be found and removed as a set.
 *   REVERT_STAGE   - phase 08 overwrote StageName in place. The original sits in Legacy_Stage__c
 *                    and is written back; the marker is cleared so the row is eligible again.
 *
 * Run with the same automation suppression as the phase being reversed. Reverting a stage with the
 * gating rules armed will simply fail on every row.
 */
public without sharing class UnificationMigrationRollbackBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    public enum RollbackMode { DELETE_CREATED, REVERT_STAGE }

    private final String batchId;
    private final RollbackMode selectedMode;
    private final String objectName;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    /**
     * @param batchId    the run to reverse - must match exactly what the phase was given
     * @param requestedMode DELETE_CREATED or REVERT_STAGE
     * @param objectName API name of the object to act on, for DELETE_CREATED
     */
    public UnificationMigrationRollbackBatch(String batchId, RollbackMode requestedMode, String objectName) {
        if (String.isBlank(batchId)) {
            throw new RollbackException('A batch id is required - rollback will not run unscoped.');
        }
        if (requestedMode == RollbackMode.DELETE_CREATED && String.isBlank(objectName)) {
            throw new RollbackException('DELETE_CREATED needs the object to delete from.');
        }
        this.batchId = batchId;
        this.selectedMode = requestedMode;
        this.objectName = objectName;
        this.summary = new UnificationMigrationUtils.Summary(
            'Rollback - ' + requestedMode.name() + (String.isBlank(objectName) ? '' : ' (' + objectName + ')'),
            batchId
        );
    }

    /** Convenience for the stage revert, which is always Opportunity. */
    public UnificationMigrationRollbackBatch(String batchId, RollbackMode requestedMode) {
        this(batchId, requestedMode, 'Opportunity');
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String bid = batchId;
        if (selectedMode == RollbackMode.REVERT_STAGE) {
            return Database.getQueryLocator([
                SELECT Id, StageName, Legacy_Stage__c
                FROM Opportunity
                WHERE Migration_Batch_Id__c = :bid
                  AND Legacy_Stage__c != null
            ]);
        }
        // DELETE_CREATED. The object varies by phase, so this one query is necessarily dynamic;
        // the batch id is still bound rather than concatenated.
        String soql = 'SELECT Id FROM ' + String.escapeSingleQuotes(objectName)
            + ' WHERE Migration_Batch_Id__c = :bid';
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        summary.processed += scope.size();

        if (selectedMode == RollbackMode.DELETE_CREATED) {
            Database.DeleteResult[] results = Database.delete(scope, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    summary.succeeded++;
                } else {
                    summary.recordError(scope[i].Id, results[i].getErrors()[0].getMessage());
                }
            }
            return;
        }

        // REVERT_STAGE - put the original stage back and release the marker.
        List<Opportunity> toUpdate = new List<Opportunity>();
        for (SObject row : scope) {
            Opportunity opp = (Opportunity) row;
            if (String.isBlank(opp.Legacy_Stage__c)) {
                summary.skipped++;
                continue;
            }
            toUpdate.add(new Opportunity(
                Id = opp.Id,
                StageName = opp.Legacy_Stage__c,
                Migration_Batch_Id__c = null,
                Migration_Date_Time__c = null
            ));
        }
        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(toUpdate, false);
            UnificationMigrationUtils.tally(results, toUpdate, summary);
        }
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class RollbackException extends Exception {}
}
