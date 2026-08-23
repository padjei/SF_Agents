/**
 * Connects CHC DMR and Case records to the Enrollment they belong to, via Account plus coverage year.
 *
 * Neither object needs schema work - both already carry Enrollment__c. What they lack is the link:
 * CHC DMR is 69.5% connected (36,329 of 52,245) and Case is 7.2% (14,635 of 203,853).
 *
 * The year field differs by object, and the choice matters more than it looks:
 *
 *   CHC DMR - Eligibility_Begin_Date__c, populated on 15,274 of the 15,916 unlinked rows (96%), and
 *             on every single unlinked row that has an Account.
 *   Case    - Coverage_Year__c, populated on 42,134 unlinked rows. The obvious-looking
 *             Enrollment_Year__c is populated on 727, so it is not a viable key.
 *
 * Account alone cannot be trusted: 221,174 Enrollments sit on roughly 73,000 Accounts, about three
 * each. Anything that survives the year filter with more than one candidate is an exception.
 */
public without sharing class SupportingObjectBackfillBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    // CASE_RECORD, not CASE - case is an Apex keyword. Field is selectedScope, not supportTarget,
    // because a field whose name matches its type case insensitively shadows the type.
    public enum SupportTarget { CHC_DMR, CASE_RECORD }

    public static final String M_ACCOUNT_YEAR = 'Account-Year';
    public static final String M_UNMATCHED    = 'Unmatched';

    public static final String X_NO_ACCOUNT    = 'No Account';
    public static final String X_NO_YEAR       = 'No Coverage Year';
    public static final String X_NO_ENROLLMENT = 'No Account Enrollment';
    public static final String X_AMBIGUOUS     = 'Ambiguous Year';
    public static final String X_NO_YEAR_MATCH = 'No Year Match';

    private final String batchId;
    private final SupportTarget selectedScope;
    private final Boolean dryRun;
    private final Integer recordLimit;
    private final Datetime runAt;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer matched = 0;

    @TestVisible
    private Map<String, Integer> exceptionCounts = new Map<String, Integer>();

    public SupportingObjectBackfillBatch(String batchId, SupportTarget requestedScope,
                                         Boolean dryRun, Integer recordLimit) {
        if (String.isBlank(batchId)) {
            throw new BackfillException('A batch id is required - it is the only handle rollback has.');
        }
        if (requestedScope == null) {
            throw new BackfillException('CHC DMR or Case must be specified.');
        }
        this.batchId = batchId;
        this.selectedScope = requestedScope;
        this.dryRun = (dryRun == true);
        this.recordLimit = recordLimit;
        this.runAt = System.now();
        this.summary = new UnificationMigrationUtils.Summary(
            'Supporting object backfill - ' + requestedScope.name() + (this.dryRun ? ' (dry run)' : ''),
            batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String soql = (selectedScope == SupportTarget.CHC_DMR)
            ? 'SELECT Id, Account__c, Eligibility_Begin_Date__c FROM CHC_DMR__c'
            : 'SELECT Id, AccountId, Coverage_Year__c FROM Case';
        soql += ' WHERE Enrollment__c = null AND Migration_Batch_Id__c = null ORDER BY Id';
        if (recordLimit != null && recordLimit > 0) {
            soql += ' LIMIT ' + String.valueOf(recordLimit);
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        Boolean isChc = (selectedScope == SupportTarget.CHC_DMR);
        String accountField = isChc ? 'Account__c' : 'AccountId';

        Set<Id> accountIds = new Set<Id>();
        for (SObject row : scope) {
            Id acctId = (Id) row.get(accountField);
            if (acctId != null) {
                accountIds.add(acctId);
            }
        }

        Map<Id, List<Enrollment__c>> byAccount = new Map<Id, List<Enrollment__c>>();
        for (Enrollment__c e : [
            SELECT Id, Account__c, Coverage_Year__c FROM Enrollment__c WHERE Account__c IN :accountIds
        ]) {
            if (!byAccount.containsKey(e.Account__c)) {
                byAccount.put(e.Account__c, new List<Enrollment__c>());
            }
            byAccount.get(e.Account__c).add(e);
        }

        List<SObject> toUpdate = new List<SObject>();
        for (SObject row : scope) {
            summary.processed++;

            Id acctId = (Id) row.get(accountField);
            String year = isChc ? yearOf((Date) row.get('Eligibility_Begin_Date__c'))
                                : (String) row.get('Coverage_Year__c');

            Id resolved = null;
            String reason = null;

            if (acctId == null) {
                reason = X_NO_ACCOUNT;
            } else {
                List<Enrollment__c> candidates = byAccount.get(acctId);
                if (candidates == null || candidates.isEmpty()) {
                    reason = X_NO_ENROLLMENT;
                } else if (candidates.size() == 1) {
                    resolved = candidates[0].Id;
                } else if (String.isBlank(year)) {
                    // Several Enrollments and nothing to choose between them.
                    reason = X_NO_YEAR;
                } else {
                    List<Enrollment__c> hits = new List<Enrollment__c>();
                    for (Enrollment__c e : candidates) {
                        if (year.equals(e.Coverage_Year__c)) {
                            hits.add(e);
                        }
                    }
                    if (hits.isEmpty()) {
                        reason = X_NO_YEAR_MATCH;
                    } else if (hits.size() > 1) {
                        reason = X_AMBIGUOUS;
                    } else {
                        resolved = hits[0].Id;
                    }
                }
            }

            SObject stamped = row.getSObjectType().newSObject((Id) row.get('Id'));
            stamped.put('Enrollment__c', resolved);
            stamped.put('Enrollment_Match_Method__c', resolved == null ? M_UNMATCHED : M_ACCOUNT_YEAR);
            stamped.put('Exception_Reason__c', reason);
            UnificationMigrationUtils.stamp(stamped, batchId, runAt);
            toUpdate.add(stamped);

            if (resolved != null) {
                matched++;
            } else {
                Integer current = exceptionCounts.get(reason);
                exceptionCounts.put(reason, (current == null ? 0 : current) + 1);
            }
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

    private static String yearOf(Date value) {
        return value == null ? null : String.valueOf(value.year());
    }

    public void finish(Database.BatchableContext bc) {
        String detail = 'Batch id: ' + batchId + '\nMatched : ' + matched + '\n\nExceptions:\n';
        if (exceptionCounts.isEmpty()) {
            detail += '  (none)\n';
        } else {
            for (String key : exceptionCounts.keySet()) {
                detail += '  ' + key.rightPad(24) + ' : ' + exceptionCounts.get(key) + '\n';
            }
        }

        Database.insert(new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = 'Supporting backfill - ' + selectedScope.name() + (dryRun ? ' (dry run)' : ''),
            Related_Object__c    = selectedScope.name(),
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' processed, ' + matched + ' matched, '
                                 + summary.failed + ' failed',
            Error_Detail__c      = detail + '\n' + summary.render()
        ), false);
        UnificationMigrationUtils.report(summary);
    }

    public class BackfillException extends Exception {}
}
