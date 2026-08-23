/**
 * Phase 03 - creates the missing annual Opportunity for an Enrollment that has none.
 *
 * Production holds 205,883 Enrollments with no Opportunity behind them. Each one is a household
 * sales journey that the pipeline cannot see.
 *
 * Two things constrain what this can produce. Production Enrollment carries no plan, carrier or
 * product field, so the Opportunity it creates has no product and cannot pass any gate beyond
 * Discovery - it is a historical record, deliberately. And an Enrollment with no Account cannot be
 * attached to a household at all, so it is reported rather than guessed at.
 *
 * Enrollment is a detail record with no owner of its own, so the created Opportunity takes the
 * default owner rather than inheriting one. Ownership mapping is a separate, approved rule.
 *
 * Re-runnable: an Enrollment already pointing at an Opportunity is excluded by the query, and the
 * link is written back in the same run, so a second pass finds nothing to do.
 */
public without sharing class EnrollmentToOpportunityBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Set<String> coverageYears;

    /** Holding stage. Products do not exist for these, so nothing further is reachable. */
    private static final String HOLDING_STAGE = 'Discovery';
    private static final String HOLDING_SUB_STAGE = 'Contacted';

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    public EnrollmentToOpportunityBatch(String batchId, Set<String> coverageYears) {
        if (String.isBlank(batchId)) {
            throw new EnrollmentMigrationException('A batch id is required - it is the only handle rollback has.');
        }
        if (coverageYears == null || coverageYears.isEmpty()) {
            throw new EnrollmentMigrationException(
                'Coverage years are required. Running unscoped would create 205,883 Opportunities.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.coverageYears = coverageYears;
        this.summary = new UnificationMigrationUtils.Summary('Phase 03 - Enrollment to Opportunity', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Set<String> years = coverageYears;
        return Database.getQueryLocator([
            SELECT Id, Name, Account__c, Account__r.Name, Coverage_Year__c,
                   Effective_Date__c, Stage__c
            FROM Enrollment__c
            WHERE Opportunity__c = null
              AND Coverage_Year__c IN :years
            ORDER BY Account__c, Coverage_Year__c
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Enrollment__c> scope) {
        List<Opportunity> toCreate = new List<Opportunity>();
        List<Enrollment__c> sources = new List<Enrollment__c>();

        for (Enrollment__c enr : scope) {
            summary.processed++;

            if (enr.Account__c == null) {
                // No household to attach to. The guide is explicit: do not guess, report it.
                summary.recordError(enr.Id, 'Enrollment has no Account - cannot place the Opportunity');
                continue;
            }

            Opportunity opp = new Opportunity(
                AccountId               = enr.Account__c,
                Name                    = buildName(enr),
                StageName               = HOLDING_STAGE,
                Opportunity_Sub_Stage__c = HOLDING_SUB_STAGE,
                CloseDate               = enr.Effective_Date__c != null
                                            ? enr.Effective_Date__c
                                            : Date.today(),
                Coverage_Year__c        = enr.Coverage_Year__c,
                Effective_Date__c       = enr.Effective_Date__c
            );
            UnificationMigrationUtils.stamp(opp, batchId, runAt);
            toCreate.add(opp);
            sources.add(enr);
        }

        if (toCreate.isEmpty()) {
            return;
        }

        Database.SaveResult[] results = Database.insert(toCreate, false);
        UnificationMigrationUtils.tally(results, toCreate, summary);

        // Write the link back, so a re-run excludes what this run already placed.
        List<Enrollment__c> toLink = new List<Enrollment__c>();
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                Enrollment__c link = new Enrollment__c(
                    Id = sources[i].Id,
                    Opportunity__c = results[i].getId()
                );
                UnificationMigrationUtils.stamp(link, batchId, runAt);
                toLink.add(link);
            }
        }
        if (!toLink.isEmpty()) {
            Database.SaveResult[] linkResults = Database.update(toLink, false);
            for (Integer i = 0; i < linkResults.size(); i++) {
                if (!linkResults[i].isSuccess()) {
                    // The Opportunity exists but the Enrollment did not take the link. Left for the
                    // next run to find, which is why the link is the re-run key rather than a flag.
                    summary.recordError(toLink[i].Id,
                        'Opportunity created but Enrollment link failed: ' + linkResults[i].getErrors()[0].getMessage());
                }
            }
        }
    }

    /** Household and coverage year, so the pipeline reads as an annual journey rather than a policy. */
    @TestVisible
    private static String buildName(Enrollment__c enr) {
        String household = (enr.Account__r != null && String.isNotBlank(enr.Account__r.Name))
            ? enr.Account__r.Name
            : 'Household';
        String year = String.isNotBlank(enr.Coverage_Year__c) ? enr.Coverage_Year__c : 'Unknown Year';
        return (household + ' - ' + year).abbreviate(120);
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class EnrollmentMigrationException extends Exception {}
}
