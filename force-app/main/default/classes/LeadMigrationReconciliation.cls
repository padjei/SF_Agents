/**
 * Reconciliation helpers for the Lead Status migration.
 *
 * Typical use:
 *   LeadMigrationReconciliation.logSnapshot('PRE-MIG');    // before the migration run
 *   ... run LeadStatusMigrationBatch ...
 *   LeadMigrationReconciliation.logSnapshot('POST-MIG');   // after
 *   Map<String,Integer> byResult = LeadMigrationReconciliation.resultCounts('MIG-2026-...');
 *   List<Lead> exceptions = LeadMigrationReconciliation.exceptions('MIG-2026-...'); // hand to Ops
 *
 * PRE/POST total Lead counts must reconcile (migration never creates or deletes Leads); the Status
 * distribution shifts per the approved mapping, and every processed record has a Transformation Result.
 */
public with sharing class LeadMigrationReconciliation {

    /** Current Lead count grouped by Status (snapshot the distribution pre and post migration). */
    public static Map<String, Integer> statusCounts() {
        Map<String, Integer> m = new Map<String, Integer>();
        for (AggregateResult ar : [SELECT Status, COUNT(Id) cnt FROM Lead GROUP BY Status]) {
            m.put(String.valueOf(ar.get('Status')), Integer.valueOf(ar.get('cnt')));
        }
        return m;
    }

    /** Transformation Result distribution for a given migration batch. */
    public static Map<String, Integer> resultCounts(String batchId) {
        Map<String, Integer> m = new Map<String, Integer>();
        for (AggregateResult ar : [
                SELECT Transformation_Result__c res, COUNT(Id) cnt
                FROM Lead WHERE Migration_Batch_Id__c = :batchId
                GROUP BY Transformation_Result__c]) {
            m.put(String.valueOf(ar.get('res')), Integer.valueOf(ar.get('cnt')));
        }
        return m;
    }

    /** Total Leads processed by a batch (should equal the sum of resultCounts). */
    public static Integer processedCount(String batchId) {
        return [SELECT COUNT() FROM Lead WHERE Migration_Batch_Id__c = :batchId];
    }

    /** Exception records for delivery to Operations. */
    public static List<Lead> exceptions(String batchId) {
        return [
            SELECT Id, Name, Legacy_Lead_Status__c, Exception_Reason__c
            FROM Lead
            WHERE Migration_Batch_Id__c = :batchId AND Transformation_Result__c = 'Exception'
        ];
    }

    /** Writes the current Status distribution to the integration log under a label (e.g. PRE/POST). */
    public static void logSnapshot(String label) {
        Map<String, Integer> counts = statusCounts();
        Integer total = 0;
        for (Integer c : counts.values()) total += c;
        insert new System_Integration_Log__c(
            Integration_Name__c = 'Lead Migration Reconciliation',
            Operation__c = label,
            Error_Date_Time__c = System.now(),
            Error_Message__c = ('total=' + total + ' ' + counts).left(255));
    }
}
