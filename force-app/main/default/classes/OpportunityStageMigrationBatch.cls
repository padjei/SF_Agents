/**
 * Phase 08 - transforms legacy Opportunity stages into the unified stage and sub-stage,
 * preserving the original stage in Legacy_Stage__c so the change can be reversed.
 *
 * Mapping comes from Opportunity_Stage_Mapping__mdt, not from code, because the Terminated split
 * rule is still open and will change after review. A mapping marked Requires_Application__c is only
 * applied where an Application actually exists; everything else is left untouched and counted as
 * skipped, which is the exception report for this phase.
 *
 * Runs AFTER Applications exist (phase 06). Running it earlier sends most of the book to the
 * exception report rather than to a stage.
 */
public without sharing class OpportunityStageMigrationBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Set<String> scopeYears;
    private final Boolean allYears;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    public OpportunityStageMigrationBatch(String batchId, Set<String> coverageYears) {
        if (String.isBlank(batchId)) {
            throw new MigrationException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.scopeYears = (coverageYears == null ? new Set<String>() : coverageYears);
        this.allYears = this.scopeYears.isEmpty();
        this.summary = new UnificationMigrationUtils.Summary('Phase 08 - Stage migration', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Set<String> years = scopeYears;
        if (allYears) {
            return Database.getQueryLocator([
                SELECT Id, StageName, Opportunity_Sub_Stage__c, Coverage_Year__c, Legacy_Stage__c
                FROM Opportunity
                WHERE Migration_Batch_Id__c = null
                ORDER BY CreatedDate
            ]);
        }
        return Database.getQueryLocator([
            SELECT Id, StageName, Opportunity_Sub_Stage__c, Coverage_Year__c, Legacy_Stage__c
            FROM Opportunity
            WHERE Migration_Batch_Id__c = null
              AND Coverage_Year__c IN :years
            ORDER BY CreatedDate
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Opportunity> scope) {
        Map<String, Opportunity_Stage_Mapping__mdt> stageMap = UnificationMigrationUtils.getStageMap();

        // Which of these Opportunities carry an Application, for mappings that demand one.
        Set<Id> oppIds = new Map<Id, Opportunity>(scope).keySet();
        Set<Id> withApplication = new Set<Id>();
        for (AggregateResult ar : [
            SELECT Opportunity__c oid
            FROM Application__c
            WHERE Opportunity__c IN :oppIds
            GROUP BY Opportunity__c
        ]) {
            withApplication.add((Id) ar.get('oid'));
        }

        List<Opportunity> toUpdate = new List<Opportunity>();

        for (Opportunity opp : scope) {
            summary.processed++;

            if (String.isBlank(opp.StageName)) {
                summary.skipped++;
                continue;
            }

            Opportunity_Stage_Mapping__mdt mapping = stageMap.get(opp.StageName.toLowerCase());
            if (mapping == null) {
                // Already on a future-state stage, or a value nobody mapped. Left alone deliberately.
                summary.skipped++;
                continue;
            }

            if (mapping.Requires_Application__c == true && !withApplication.contains(opp.Id)) {
                // The mapping rule says this stage is only valid with a submitted Application.
                summary.skipped++;
                continue;
            }

            Opportunity row = new Opportunity(Id = opp.Id);
            // Preserve the original once. A re-run must not overwrite it with the migrated value.
            row.Legacy_Stage__c = String.isBlank(opp.Legacy_Stage__c) ? opp.StageName : opp.Legacy_Stage__c;
            row.StageName = mapping.Future_Stage__c;
            if (String.isNotBlank(mapping.Future_Sub_Stage__c)) {
                row.Opportunity_Sub_Stage__c = mapping.Future_Sub_Stage__c;
            }
            UnificationMigrationUtils.stamp(row, batchId, runAt);
            toUpdate.add(row);
        }

        if (!toUpdate.isEmpty()) {
            // Partial success: a failed row keeps a null marker and is picked up by the next run.
            Database.SaveResult[] results = Database.update(toUpdate, false);
            UnificationMigrationUtils.tally(results, toUpdate, summary);
        }
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class MigrationException extends Exception {}
}
