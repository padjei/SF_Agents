/**
 * Rolls back a Lead Status migration batch: restores Status and Closed Reason from the preserved
 * legacy values and clears the migration-control fields, for Leads stamped with the given
 * Migration Batch Id.
 *
 * SCOPE: reverses STATUS / field changes only. It does NOT un-convert Leads or remove any
 * Account/Contact/Opportunity created by QualifiedConversionBatch (Lead conversion is irreversible).
 * Use a DISTINCT batch id for the conversion phase so a status rollback never touches conversions.
 * Run as a System Administrator (Modify All Data) if relabeled converted Leads are in scope.
 *
 * Idempotent: only Leads still carrying the batch id + a preserved legacy status are processed.
 */
public without sharing class LeadMigrationRollbackBatch implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    public Integer restored = 0, failures = 0;
    public List<String> errorSamples = new List<String>();

    public LeadMigrationRollbackBatch(String batchId) {
        this.batchId = batchId;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Legacy_Lead_Status__c, Original_Closure_Value__c
            FROM Lead
            WHERE Migration_Batch_Id__c = :batchId AND Legacy_Lead_Status__c != null
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Lead> scope) {
        List<Lead> restore = new List<Lead>();
        for (Lead ld : scope) {
            restore.add(new Lead(
                Id = ld.Id,
                Status = ld.Legacy_Lead_Status__c,
                Closed_Reason__c = ld.Original_Closure_Value__c,
                Migration_Batch_Id__c = null,
                Legacy_Lead_Status__c = null,
                Original_Closure_Value__c = null,
                Migration_Date_Time__c = null,
                Transformation_Result__c = null,
                Reconciliation_Status__c = null,
                Exception_Reason__c = null));
        }
        Database.SaveResult[] results = Database.update(restore, false);
        for (Database.SaveResult sr : results) {
            if (sr.isSuccess()) {
                restored++;
            } else {
                failures++;
                if (errorSamples.size() < 5) {
                    errorSamples.add(sr.getErrors()[0].getStatusCode() + ': ' + sr.getErrors()[0].getMessage());
                }
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        String summary = 'ROLLBACK batch=' + batchId + ' restored=' + restored + ' failures=' + failures;
        System.debug(summary);
        List<System_Integration_Log__c> logs = new List<System_Integration_Log__c>{
            new System_Integration_Log__c(Integration_Name__c = 'Lead Migration Rollback',
                Operation__c = batchId, Error_Date_Time__c = System.now(),
                Error_Message__c = summary.left(255))};
        for (String s : errorSamples) {
            logs.add(new System_Integration_Log__c(Integration_Name__c = 'Lead Migration Rollback',
                Operation__c = batchId + ' FAILURE', Error_Date_Time__c = System.now(),
                Error_Message__c = s.left(255)));
        }
        insert logs;
    }
}
