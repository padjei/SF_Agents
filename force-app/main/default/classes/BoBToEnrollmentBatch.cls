/**
 * Backfills Book_of_Business__c.Enrollment__c, then carries each resolved Enrollment across to the
 * Policy that row points at.
 *
 * Policy is matched by inheritance rather than on its own attributes, because it holds none:
 * Holder_Last_Name__c is populated on 4 of 121,678 rows in Production. The traversal runs
 * Book of Business -> Policy, never the reverse, because Policy__c.Book_of_Business__c is populated
 * on zero rows - the relationship is only ever written from the Book of Business side.
 *
 * Every write is stamped with the batch id, which is what makes the run reversible and what scopes
 * the exception report. A dry run performs no DML at all and exists to produce the distribution
 * before anyone commits to the real thing.
 */
public without sharing class BoBToEnrollmentBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Boolean dryRun;
    private final Integer recordLimit;
    private final Boolean onlyUnlinked;
    private final Datetime runAt;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    /** Distribution by match method, carried across chunks so a dry run can be read without SOQL. */
    @TestVisible
    private Map<String, Integer> methodCounts = new Map<String, Integer>();

    @TestVisible
    private Map<String, Integer> exceptionCounts = new Map<String, Integer>();

    @TestVisible
    private Integer policiesLinked = 0;

    @TestVisible
    private Integer policiesConflicted = 0;

    public BoBToEnrollmentBatch(String batchId, Boolean dryRun, Integer recordLimit, Boolean onlyUnlinked) {
        if (String.isBlank(batchId)) {
            throw new BackfillException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.dryRun = (dryRun == true);
        this.recordLimit = recordLimit;
        this.onlyUnlinked = (onlyUnlinked != false);
        this.runAt = System.now();
        this.summary = new UnificationMigrationUtils.Summary(
            'Policy and Book of Business realignment' + (this.dryRun ? ' (dry run)' : ''), batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String soql =
            'SELECT Id, Enrollment__c, Opportunity__c, Contact__c, Policy__c, Policy_Number__c, '
          + '       Effective_Date__c, Member_First_Name__c, Member_Last_Name__c, Member_DOB__c '
          + 'FROM Book_of_Business__c';
        if (onlyUnlinked) {
            soql += ' WHERE Enrollment__c = null';
        }
        soql += ' ORDER BY Id';
        if (recordLimit != null && recordLimit > 0) {
            // Integer, so it cannot carry an injection payload.
            soql += ' LIMIT ' + String.valueOf(recordLimit);
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<Book_of_Business__c> scope) {
        PolicyBoBEnrollmentMatchService.Context ctx = PolicyBoBEnrollmentMatchService.buildContext(scope);

        List<Book_of_Business__c> toUpdate = new List<Book_of_Business__c>();
        Map<Id, Id> enrollmentByPolicy = new Map<Id, Id>();
        Set<Id> conflictedPolicies = new Set<Id>();

        for (Book_of_Business__c bob : scope) {
            summary.processed++;
            PolicyBoBEnrollmentMatchService.Match m = PolicyBoBEnrollmentMatchService.match(bob, ctx);

            tallyMethod(m.method);
            if (m.exceptionReason != null) {
                tallyException(m.exceptionReason);
            }

            if (m.method == PolicyBoBEnrollmentMatchService.M_EXISTING) {
                // Already linked by somebody else. Left exactly as found.
                summary.skipped++;
                continue;
            }

            Book_of_Business__c row = new Book_of_Business__c(Id = bob.Id);
            row.Enrollment__c               = m.enrollmentId;
            row.Enrollment_Match_Method__c  = m.method;
            row.Exception_Reason__c         = m.exceptionReason;
            UnificationMigrationUtils.stamp(row, batchId, runAt);
            toUpdate.add(row);

            // Only a matched row has an Enrollment to pass down to its Policy.
            if (m.matched() && bob.Policy__c != null) {
                if (enrollmentByPolicy.containsKey(bob.Policy__c)
                    && enrollmentByPolicy.get(bob.Policy__c) != m.enrollmentId) {
                    // Two Book of Business rows claim the same Policy for different Enrollments.
                    conflictedPolicies.add(bob.Policy__c);
                } else {
                    enrollmentByPolicy.put(bob.Policy__c, m.enrollmentId);
                }
            }
        }

        if (dryRun) {
            summary.succeeded += toUpdate.size();
            countPolicyOutcomes(enrollmentByPolicy, conflictedPolicies);
            return;
        }

        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(toUpdate, false);
            UnificationMigrationUtils.tally(results, toUpdate, summary);
        }

        applyPolicyInheritance(enrollmentByPolicy, conflictedPolicies);
    }

    /**
     * Writes the Enrollment onto each Policy reached through a matched Book of Business row.
     *
     * A Policy already carrying a different Enrollment is a conflict, not an update. The earlier
     * value wins and the row is reported, because the second claim is no more trustworthy than the
     * first and silently overwriting one would destroy the evidence that they disagreed.
     */
    private void applyPolicyInheritance(Map<Id, Id> enrollmentByPolicy, Set<Id> conflictedPolicies) {
        if (enrollmentByPolicy.isEmpty() && conflictedPolicies.isEmpty()) {
            return;
        }

        Set<Id> policyIds = new Set<Id>(enrollmentByPolicy.keySet());
        policyIds.addAll(conflictedPolicies);

        List<Policy__c> toUpdate = new List<Policy__c>();
        for (Policy__c existing : [SELECT Id, Enrollment__c FROM Policy__c WHERE Id IN :policyIds]) {
            Id proposed = enrollmentByPolicy.get(existing.Id);
            Boolean conflicted = conflictedPolicies.contains(existing.Id)
                || (existing.Enrollment__c != null && proposed != null && existing.Enrollment__c != proposed);

            Policy__c row = new Policy__c(Id = existing.Id);
            if (conflicted) {
                row.Enrollment_Match_Method__c = PolicyBoBEnrollmentMatchService.M_UNMATCHED;
                row.Exception_Reason__c        = 'Conflicting Parents';
                policiesConflicted++;
            } else if (existing.Enrollment__c != null) {
                // Already correct. Nothing to write.
                continue;
            } else {
                row.Enrollment__c              = proposed;
                row.Enrollment_Match_Method__c = 'Inherited from Book of Business';
                row.Exception_Reason__c        = null;
                policiesLinked++;
            }
            UnificationMigrationUtils.stamp(row, batchId, runAt);
            toUpdate.add(row);
        }

        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(toUpdate, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (!results[i].isSuccess()) {
                    summary.recordError(toUpdate[i].Id, results[i].getErrors()[0].getMessage());
                }
            }
        }
    }

    /** Dry-run equivalent of applyPolicyInheritance - counts the same outcomes, writes nothing. */
    private void countPolicyOutcomes(Map<Id, Id> enrollmentByPolicy, Set<Id> conflictedPolicies) {
        policiesConflicted += conflictedPolicies.size();
        for (Id policyId : enrollmentByPolicy.keySet()) {
            if (!conflictedPolicies.contains(policyId)) {
                policiesLinked++;
            }
        }
    }

    private void tallyMethod(String method) {
        Integer current = methodCounts.get(method);
        methodCounts.put(method, (current == null ? 0 : current) + 1);
    }

    private void tallyException(String reason) {
        Integer current = exceptionCounts.get(reason);
        exceptionCounts.put(reason, (current == null ? 0 : current) + 1);
    }

    /**
     * A dry run writes nothing to Book of Business, so the distribution it produces is the entire
     * point of running it - and a counter that only lives on the serialised batch instance is
     * unreadable from anywhere. The run log is where the gate decision is actually made.
     */
    private void writeRunLog() {
        String detail = 'Batch id: ' + batchId + '\n\nMatch methods:\n' + renderCounts(methodCounts)
            + '\nException reasons:\n' + renderCounts(exceptionCounts)
            + '\nPolicies linked     : ' + policiesLinked
            + '\nPolicies conflicted : ' + policiesConflicted
            + '\n\n' + summary.render();

        System_Integration_Log__c log = new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = (dryRun ? 'Dry Run' : 'Live Run'),
            Related_Object__c    = 'Book_of_Business__c',
            // The log field holds 20 characters; the full id is in the detail either way.
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' processed, ' + summary.succeeded + ' written, '
                                 + summary.skipped + ' skipped, ' + summary.failed + ' failed',
            Error_Detail__c      = detail
        );
        Database.insert(log, false);
    }

    private String renderCounts(Map<String, Integer> counts) {
        if (counts.isEmpty()) {
            return '  (none)\n';
        }
        String out = '';
        for (String key : counts.keySet()) {
            out += '  ' + key + ' : ' + counts.get(key) + '\n';
        }
        return out;
    }

    public void finish(Database.BatchableContext bc) {
        writeRunLog();
        UnificationMigrationUtils.report(summary);
    }

    public class BackfillException extends Exception {}
}
