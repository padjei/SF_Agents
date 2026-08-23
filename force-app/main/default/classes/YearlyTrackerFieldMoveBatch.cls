/**
 * Rehomes the outreach counter and its reset date from Yearly Tracker to Account, so the tracker can
 * be marked non-authoritative without stranding the only copy of that data.
 *
 * Driven over Account rather than over Yearly Tracker, deliberately. A tracker is per coverage year
 * and an Account carries about two of them, so the move is a collapse: several source rows compete
 * for one destination field. Batching over the source would split an Account's trackers across
 * chunks and let whichever chunk ran last win at random. Batching over the destination means every
 * competing tracker is in hand at the moment the decision is made, and the most recent coverage year
 * wins every time.
 *
 * Only two fields move. HH_Referral__c is deliberately NOT included - see the class comment on
 * conflictsObserved and the note in the build log: Account already derives a referral from Contact,
 * and the tracker's value is year-scoped, so collapsing it would both duplicate an existing field
 * and silently discard the older of two different answers.
 */
public without sharing class YearlyTrackerFieldMoveBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Boolean dryRun;
    private final Integer recordLimit;
    private final Datetime runAt;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer accountsWritten = 0;

    /**
     * Accounts where more than one tracker held a value and the values disagreed. The most recent
     * year won; this is the count of answers that were discarded, reported rather than buried.
     */
    @TestVisible
    private Integer conflictsObserved = 0;

    public YearlyTrackerFieldMoveBatch(String batchId, Boolean dryRun, Integer recordLimit) {
        if (String.isBlank(batchId)) {
            throw new FieldMoveException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.dryRun = (dryRun == true);
        this.recordLimit = recordLimit;
        this.runAt = System.now();
        this.summary = new UnificationMigrationUtils.Summary(
            'Yearly Tracker field move' + (this.dryRun ? ' (dry run)' : ''), batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String soql =
            'SELECT Id FROM Account WHERE Id IN '
          + '(SELECT Account__c FROM Yearly_Tracker__c '
          + ' WHERE Consecutive_Outbound_Count__c != null OR Last_Counter_Reset_Date__c != null)'
          + ' ORDER BY Id';
        if (recordLimit != null && recordLimit > 0) {
            soql += ' LIMIT ' + String.valueOf(recordLimit);
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        Set<Id> accountIds = new Map<Id, Account>(scope).keySet();

        // Ordered so the most recent coverage year is seen last and therefore wins.
        Map<Id, List<Yearly_Tracker__c>> byAccount = new Map<Id, List<Yearly_Tracker__c>>();
        for (Yearly_Tracker__c yt : [
            SELECT Id, Account__c, Year__c, Consecutive_Outbound_Count__c, Last_Counter_Reset_Date__c
            FROM Yearly_Tracker__c
            WHERE Account__c IN :accountIds
              AND (Consecutive_Outbound_Count__c != null OR Last_Counter_Reset_Date__c != null)
            ORDER BY Account__c, Year__c ASC NULLS FIRST
        ]) {
            if (!byAccount.containsKey(yt.Account__c)) {
                byAccount.put(yt.Account__c, new List<Yearly_Tracker__c>());
            }
            byAccount.get(yt.Account__c).add(yt);
        }

        List<Account> accountsToUpdate = new List<Account>();
        List<Yearly_Tracker__c> trackersToStamp = new List<Yearly_Tracker__c>();

        for (Account acct : scope) {
            summary.processed++;
            List<Yearly_Tracker__c> trackers = byAccount.get(acct.Id);
            if (trackers == null || trackers.isEmpty()) {
                summary.skipped++;
                continue;
            }

            // Last in the ordered list is the most recent year.
            Yearly_Tracker__c winner = trackers[trackers.size() - 1];

            if (trackers.size() > 1 && disagrees(trackers, winner)) {
                conflictsObserved++;
            }

            accountsToUpdate.add(new Account(
                Id                            = acct.Id,
                Consecutive_Outbound_Count__c = winner.Consecutive_Outbound_Count__c,
                Last_Counter_Reset_Date__c    = winner.Last_Counter_Reset_Date__c
            ));

            // Stamp every tracker that took part, so rollback can find the whole set.
            for (Yearly_Tracker__c yt : trackers) {
                Yearly_Tracker__c marked = new Yearly_Tracker__c(Id = yt.Id);
                UnificationMigrationUtils.stamp(marked, batchId, runAt);
                trackersToStamp.add(marked);
            }
            accountsWritten++;
        }

        if (dryRun) {
            summary.succeeded += accountsToUpdate.size();
            return;
        }
        if (!accountsToUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(accountsToUpdate, false);
            UnificationMigrationUtils.tally(results, accountsToUpdate, summary);
        }
        if (!trackersToStamp.isEmpty()) {
            Database.update(trackersToStamp, false);
        }
    }

    /** True when any losing tracker held a different answer from the one that won. */
    private static Boolean disagrees(List<Yearly_Tracker__c> trackers, Yearly_Tracker__c winner) {
        for (Yearly_Tracker__c yt : trackers) {
            if (yt.Id == winner.Id) {
                continue;
            }
            if (yt.Consecutive_Outbound_Count__c != null
                && yt.Consecutive_Outbound_Count__c != winner.Consecutive_Outbound_Count__c) {
                return true;
            }
            if (yt.Last_Counter_Reset_Date__c != null
                && yt.Last_Counter_Reset_Date__c != winner.Last_Counter_Reset_Date__c) {
                return true;
            }
        }
        return false;
    }

    public void finish(Database.BatchableContext bc) {
        Database.insert(new System_Integration_Log__c(
            Integration_Name__c  = 'Policy and Book of Business realignment',
            Operation__c         = 'Yearly Tracker field move' + (dryRun ? ' (dry run)' : ''),
            Related_Object__c    = 'Yearly_Tracker__c',
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' Accounts processed, ' + accountsWritten
                                 + ' written, ' + conflictsObserved + ' with discarded answers',
            Error_Detail__c      = 'Batch id: ' + batchId
                                 + '\nAccounts written              : ' + accountsWritten
                                 + '\nAccounts with a discarded value: ' + conflictsObserved
                                 + '\n\nFields moved: Consecutive_Outbound_Count__c, Last_Counter_Reset_Date__c'
                                 + '\nHH_Referral__c deliberately excluded - Account already derives'
                                 + '\na referral from Contact and the tracker value is year scoped.'
                                 + '\n\n' + summary.render()
        ), false);
        UnificationMigrationUtils.report(summary);
    }

    public class FieldMoveException extends Exception {}
}
