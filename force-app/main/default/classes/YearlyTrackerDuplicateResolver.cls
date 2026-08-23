/**
 * Collapses duplicate Yearly Trackers so Yearly_Tracker_Key__c can carry a unique constraint.
 *
 * Production holds 265,931 trackers against 265,440 distinct Account and Year pairs - 491 rows that
 * a unique key would reject. The field deploys clean in UniProject because the sandbox has none;
 * in Production this batch has to run first, against a non-unique version of the field.
 *
 * Driven over Account rather than over the tracker, for the same reason the field move is: an
 * Account's trackers must all be in hand when the winner is chosen, and batching over the child
 * would split them across chunks.
 *
 * Nothing is discarded silently. The winner absorbs every value the losers hold that it is missing,
 * so a duplicate carrying the only Case link or the only Notes does not take them to the grave.
 * Losers are stamped with the batch id before deletion, which puts them in the Recycle Bin as an
 * identifiable set rather than as scattered rows.
 */
public without sharing class YearlyTrackerDuplicateResolver
    implements Database.Batchable<SObject>, Database.Stateful {

    /** Fields the winner absorbs from a loser when the winner's own value is blank. */
    private static final List<String> MERGEABLE = new List<String>{
        'Enrollment__c', 'Opportunity__c', 'Ancillary_Opportunity__c', 'Case__c',
        'Contact__c', 'Application__c', 'Notes__c', 'HH_Referral__c',
        'Consecutive_Outbound_Count__c', 'Last_Counter_Reset_Date__c'
    };

    /** Relationships that make one duplicate richer than another. */
    private static final List<String> WEIGHTED = new List<String>{
        'Enrollment__c', 'Application__c', 'Opportunity__c', 'Case__c',
        'Ancillary_Opportunity__c', 'Contact__c'
    };

    private final String batchId;
    private final Boolean dryRun;
    private final Datetime runAt;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    @TestVisible
    private Integer groupsResolved = 0;

    @TestVisible
    private Integer rowsRemoved = 0;

    @TestVisible
    private Integer valuesRescued = 0;

    public YearlyTrackerDuplicateResolver(String batchId, Boolean dryRun) {
        if (String.isBlank(batchId)) {
            throw new ResolverException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.dryRun = (dryRun != false);
        this.runAt = System.now();
        this.summary = new UnificationMigrationUtils.Summary(
            'Yearly Tracker duplicate resolution' + (this.dryRun ? ' (dry run)' : ''), batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id FROM Account WHERE Id IN (SELECT Account__c FROM Yearly_Tracker__c) ORDER BY Id');
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        Set<Id> accountIds = new Map<Id, Account>(scope).keySet();

        String soql = 'SELECT Id, Account__c, Year__c, CreatedDate, ' + String.join(MERGEABLE, ', ')
            + ' FROM Yearly_Tracker__c WHERE Account__c IN :accountIds ORDER BY CreatedDate ASC';
        Map<String, List<Yearly_Tracker__c>> byKey = new Map<String, List<Yearly_Tracker__c>>();
        for (Yearly_Tracker__c yt : (List<Yearly_Tracker__c>) Database.query(soql)) {
            String key = String.valueOf(yt.Account__c) + '_' + yt.Year__c;
            if (!byKey.containsKey(key)) {
                byKey.put(key, new List<Yearly_Tracker__c>());
            }
            byKey.get(key).add(yt);
        }

        List<Yearly_Tracker__c> winners = new List<Yearly_Tracker__c>();
        List<Yearly_Tracker__c> losers = new List<Yearly_Tracker__c>();

        for (String key : byKey.keySet()) {
            List<Yearly_Tracker__c> bucket = byKey.get(key);
            summary.processed += bucket.size();
            if (bucket.size() == 1) {
                continue;
            }
            groupsResolved++;

            Resolution r = resolveBucket(bucket);
            valuesRescued += r.rescued;
            rowsRemoved += r.losers.size();

            if (r.rescued > 0) {
                UnificationMigrationUtils.stamp(r.winner, batchId, runAt);
                winners.add(r.winner);
            }
            for (Yearly_Tracker__c loser : r.losers) {
                Yearly_Tracker__c doomed = new Yearly_Tracker__c(Id = loser.Id);
                UnificationMigrationUtils.stamp(doomed, batchId, runAt);
                losers.add(doomed);
            }
        }

        if (dryRun) {
            summary.succeeded += losers.size();
            return;
        }

        // Absorb first, delete second. The other order loses whatever only a loser held.
        if (!winners.isEmpty()) {
            Database.SaveResult[] saved = Database.update(winners, false);
            UnificationMigrationUtils.tally(saved, winners, summary);
        }
        if (!losers.isEmpty()) {
            Database.update(losers, false);
            Database.DeleteResult[] removed = Database.delete(losers, false);
            for (Integer i = 0; i < removed.size(); i++) {
                if (!removed[i].isSuccess()) {
                    summary.recordError(losers[i].Id, removed[i].getErrors()[0].getMessage());
                }
            }
        }
    }

    /**
     * The decision for one Account-and-Year bucket, separated from the DML so it can be tested
     * directly. Once Yearly_Tracker_Key__c is unique the database will not accept a duplicate, so an
     * integration test cannot stage the situation this class exists to clean up - only Production,
     * where the key is not yet unique, still has it.
     */
    public class Resolution {
        public Yearly_Tracker__c winner;
        public List<Yearly_Tracker__c> losers = new List<Yearly_Tracker__c>();
        public Integer rescued = 0;
    }

    @TestVisible
    private static Resolution resolveBucket(List<Yearly_Tracker__c> bucket) {
        Resolution r = new Resolution();
        Yearly_Tracker__c keeper = pickWinner(bucket);
        r.winner = new Yearly_Tracker__c(Id = keeper.Id);

        for (Yearly_Tracker__c loser : bucket) {
            if (loser.Id == keeper.Id) {
                continue;
            }
            for (String field : MERGEABLE) {
                if (keeper.get(field) == null && r.winner.get(field) == null && loser.get(field) != null) {
                    r.winner.put(field, loser.get(field));
                    r.rescued++;
                }
            }
            r.losers.add(loser);
        }
        return r;
    }

    /** Richest by populated relationships, then oldest. Oldest wins ties so history stays anchored. */
    @TestVisible
    private static Yearly_Tracker__c pickWinner(List<Yearly_Tracker__c> bucket) {
        Yearly_Tracker__c best = null;
        Integer bestScore = -1;
        for (Yearly_Tracker__c yt : bucket) {
            Integer score = 0;
            for (String field : WEIGHTED) {
                if (yt.get(field) != null) {
                    score++;
                }
            }
            if (score > bestScore) {
                bestScore = score;
                best = yt;
            }
        }
        return best;
    }

    public void finish(Database.BatchableContext bc) {
        Database.insert(new System_Integration_Log__c(
            Integration_Name__c  = 'Yearly Tracker relationships',
            Operation__c         = 'Duplicate resolution' + (dryRun ? ' (dry run)' : ''),
            Related_Object__c    = 'Yearly_Tracker__c',
            Related_Record_Id__c = batchId.left(20),
            Status__c            = (summary.failed > 0 ? 'Completed with errors' : 'Completed'),
            Error_Date_Time__c   = System.now(),
            Error_Message__c     = summary.processed + ' trackers seen, ' + groupsResolved
                                 + ' duplicate groups, ' + rowsRemoved + ' rows removed',
            Error_Detail__c      = 'Batch id: ' + batchId
                                 + '\nDuplicate groups resolved : ' + groupsResolved
                                 + '\nRows removed              : ' + rowsRemoved
                                 + '\nValues rescued into winner: ' + valuesRescued
                                 + '\n\n' + summary.render()
        ), false);
        UnificationMigrationUtils.report(summary);
    }

    public class ResolverException extends Exception {}
}
