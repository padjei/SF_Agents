/**
 * Produces the pre-migration and post-migration counts the definition of done asks to be reconciled.
 *
 * Take a snapshot before the run and one after; the difference is what the run did, and it has to
 * agree with the run log. Every figure comes from an aggregate query rather than from the batch's own
 * counters, deliberately - a run that miscounts itself would otherwise reconcile against its own
 * mistake.
 */
public without sharing class PolicyBoBReconciliation {

    /**
     * @param batchId scopes the "this run" figures. Pass null for a pre-migration baseline, where
     *                nothing is stamped yet.
     */
    public static Map<String, Integer> snapshot(String batchId) {
        Map<String, Integer> counts = new Map<String, Integer>();

        counts.put('bob_total',            countOf('Book_of_Business__c', null));
        counts.put('bob_linked',           countOf('Book_of_Business__c', 'Enrollment__c != null'));
        counts.put('bob_unmatched',        countOf('Book_of_Business__c', 'Exception_Reason__c != null'));
        counts.put('policy_total',         countOf('Policy__c', null));
        counts.put('policy_linked',        countOf('Policy__c', 'Enrollment__c != null'));
        counts.put('policy_orphan',        countOf('Policy__c', 'Enrollment__c = null'));
        counts.put('task_on_opportunity',  countOf('Task', 'What.Type = \'Opportunity\''));
        counts.put('task_on_enrollment',   countOf('Task', 'What.Type = \'Enrollment__c\''));
        counts.put('event_on_opportunity', countOf('Event', 'What.Type = \'Opportunity\''));
        counts.put('event_on_enrollment',  countOf('Event', 'What.Type = \'Enrollment__c\''));

        if (String.isNotBlank(batchId)) {
            counts.put('bob_this_run',    countOf('Book_of_Business__c', 'Migration_Batch_Id__c = :bid', batchId));
            counts.put('policy_this_run', countOf('Policy__c', 'Migration_Batch_Id__c = :bid', batchId));
            counts.put('task_this_run',   countOf('Task', 'Migration_Batch_Id__c = :bid', batchId));
            counts.put('event_this_run',  countOf('Event', 'Migration_Batch_Id__c = :bid', batchId));
        }
        return counts;
    }

    /** Distribution of match methods, for the gate decision. */
    public static Map<String, Integer> methodDistribution(String objectName, String batchId) {
        Map<String, Integer> out = new Map<String, Integer>();
        String bid = batchId;
        String soql = 'SELECT Enrollment_Match_Method__c m, COUNT(Id) c FROM '
            + String.escapeSingleQuotes(objectName)
            + (String.isBlank(bid) ? '' : ' WHERE Migration_Batch_Id__c = :bid')
            + ' GROUP BY Enrollment_Match_Method__c';
        for (AggregateResult ar : Database.query(soql)) {
            String method = (String) ar.get('m');
            out.put(method == null ? '(none)' : method, (Integer) ar.get('c'));
        }
        return out;
    }

    /** Distribution of exception reasons - the population handed to the business. */
    public static Map<String, Integer> exceptionDistribution(String objectName, String batchId) {
        Map<String, Integer> out = new Map<String, Integer>();
        String bid = batchId;
        String soql = 'SELECT Exception_Reason__c r, COUNT(Id) c FROM '
            + String.escapeSingleQuotes(objectName)
            + ' WHERE Exception_Reason__c != null'
            + (String.isBlank(bid) ? '' : ' AND Migration_Batch_Id__c = :bid')
            + ' GROUP BY Exception_Reason__c';
        for (AggregateResult ar : Database.query(soql)) {
            out.put((String) ar.get('r'), (Integer) ar.get('c'));
        }
        return out;
    }

    /**
     * Policy records no Book of Business row points at. These can never be linked by any rule, so
     * they belong on the exception report as a data finding rather than a migration defect.
     * Measured at 48,609 of 121,678 in Production.
     */
    public static Integer countPolicyWithNoParent() {
        return Database.countQuery(
            'SELECT COUNT() FROM Policy__c WHERE Id NOT IN '
          + '(SELECT Policy__c FROM Book_of_Business__c WHERE Policy__c != null)');
    }

    /** Writes a snapshot to the run log so before and after are both durable and comparable. */
    public static Id logSnapshot(String label, String batchId) {
        Map<String, Integer> counts = snapshot(batchId);

        String detail = 'Snapshot: ' + label
            + '\nBatch id: ' + (String.isBlank(batchId) ? '(baseline - none)' : batchId) + '\n\n';
        for (String key : counts.keySet()) {
            detail += '  ' + key.rightPad(22) + ' : ' + counts.get(key) + '\n';
        }
        detail += '\nBook of Business match methods:\n' + render(methodDistribution('Book_of_Business__c', batchId));
        detail += '\nBook of Business exceptions:\n' + render(exceptionDistribution('Book_of_Business__c', batchId));
        detail += '\nPolicy match methods:\n' + render(methodDistribution('Policy__c', batchId));
        detail += '\nPolicy with no Book of Business parent : ' + countPolicyWithNoParent() + '\n';

        System_Integration_Log__c log = new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = 'Reconciliation - ' + label,
            Related_Object__c    = 'Book_of_Business__c',
            Related_Record_Id__c = (String.isBlank(batchId) ? 'BASELINE' : batchId.left(20)),
            Status__c            = 'Completed',
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = 'BoB ' + counts.get('bob_linked') + '/' + counts.get('bob_total')
                                 + ' linked, Policy ' + counts.get('policy_linked') + '/'
                                 + counts.get('policy_total') + ' linked',
            Error_Detail__c      = detail
        );
        Database.insert(log, false);
        return log.Id;
    }

    private static String render(Map<String, Integer> counts) {
        if (counts.isEmpty()) {
            return '  (none)\n';
        }
        String out = '';
        for (String key : counts.keySet()) {
            out += '  ' + key.rightPad(32) + ' : ' + counts.get(key) + '\n';
        }
        return out;
    }

    private static Integer countOf(String objectName, String whereClause) {
        return countOf(objectName, whereClause, null);
    }

    private static Integer countOf(String objectName, String whereClause, String batchId) {
        String bid = batchId;
        String soql = 'SELECT COUNT() FROM ' + String.escapeSingleQuotes(objectName)
            + (String.isBlank(whereClause) ? '' : ' WHERE ' + whereClause);
        return Database.countQuery(soql);
    }
}
