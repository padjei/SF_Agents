/**
 * Lead Status migration engine (SF Unification).
 *
 * Reads Lead_Status_Mapping__mdt and transforms legacy Lead.Status values into the
 * future-state lifecycle, preserving the original status for audit/rollback and stamping
 * migration-control fields. Designed to run as the migration user (holding the
 * Bypass_Lead_Automation permission) so guarded Lead flows/triggers are suppressed;
 * DLRS rollups still run.
 *
 * Idempotent & restartable: only records with a null Migration_Batch_Id are processed,
 * so re-running picks up anything not yet migrated (including prior failures).
 * Reversible: Legacy_Lead_Status__c + Migration_Batch_Id__c support a rollback batch.
 *
 * Does NOT convert Leads. Records mapped with Requires_Conversion (open Qualified) are
 * flagged 'Pending Conversion' for the separate QualifiedConversionBatch.
 */
public without sharing class LeadStatusMigrationBatch implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private Map<String, Lead_Status_Mapping__mdt> mappingByLegacy;
    private Set<String> skipStatuses = new Set<String>();
    private String convertedStatusLabel;

    // Stateful reconciliation counters
    public Integer processed = 0, migrated = 0, exceptions = 0,
                   relabeledConverted = 0, alreadyConverted = 0, pendingConversion = 0, failures = 0;
    public List<String> errorSamples = new List<String>();

    public LeadStatusMigrationBatch(String batchId) {
        this.batchId = String.isBlank(batchId) ? 'MIG-' + System.now().format('yyyyMMdd-HHmmss') : batchId;
        this.runAt = System.now();
        this.mappingByLegacy = new Map<String, Lead_Status_Mapping__mdt>();
        for (Lead_Status_Mapping__mdt m : [
                SELECT Legacy_Status__c, Future_Status__c, Is_Closed__c, Closed_Reason_Value__c,
                       Requires_Conversion__c, Is_Ambiguous__c, Skip_Migration__c
                FROM Lead_Status_Mapping__mdt WHERE Active__c = true]) {
            if (m.Legacy_Status__c != null) {
                mappingByLegacy.put(m.Legacy_Status__c.toLowerCase(), m);
                if (m.Skip_Migration__c == true) skipStatuses.add(m.Legacy_Status__c);
            }
        }
        for (LeadStatus ls : [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1]) {
            convertedStatusLabel = ls.MasterLabel;   // e.g. 'Converted'
        }
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Exclude statuses flagged Skip_Migration (e.g. New stays New, untouched).
        String soql = 'SELECT Id, Status, IsConverted, Closed_Reason__c, Closed_Date_Time__c '
            + 'FROM Lead WHERE Migration_Batch_Id__c = null';
        if (!skipStatuses.isEmpty()) {
            soql += ' AND Status NOT IN :skipStatuses';
        }
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext bc, List<Lead> scope) {
        List<Lead> toUpdate = new List<Lead>();

        for (Lead ld : scope) {
            processed++;
            // Minimal update object: write ONLY migration fields, so read-only/system fields
            // (e.g. IsConverted) are never in the DML payload that managed automation inspects.
            Lead u = new Lead(Id = ld.Id);
            u.Legacy_Lead_Status__c     = ld.Status;
            u.Original_Closure_Value__c = ld.Closed_Reason__c;
            u.Migration_Batch_Id__c     = batchId;
            u.Migration_Date_Time__c    = runAt;
            u.Reconciliation_Status__c  = 'Pending';

            // 1) Converted Leads: align Status to the converted status so all converted
            //    records end on 'Converted' (e.g. Qualified + IsConverted -> Converted).
            //    Never converts or un-converts; only relabels the frozen Status value.
            if (ld.IsConverted) {
                if (convertedStatusLabel != null && ld.Status != convertedStatusLabel) {
                    u.Status = convertedStatusLabel;
                    u.Transformation_Result__c = 'Converted';
                    relabeledConverted++;
                } else {
                    u.Transformation_Result__c = 'Skipped - Already Converted';
                    alreadyConverted++;
                }
                toUpdate.add(u);
                continue;
            }

            Lead_Status_Mapping__mdt m =
                mappingByLegacy.get(ld.Status == null ? '' : ld.Status.toLowerCase());

            // 2) No mapping or explicitly ambiguous -> exception for Ops
            if (m == null) {
                markException(u, 'No active mapping for legacy status: ' + ld.Status);
                toUpdate.add(u);
                continue;
            }
            if (m.Is_Ambiguous__c) {
                markException(u, 'Ambiguous legacy status requires Operations review: ' + ld.Status);
                toUpdate.add(u);
                continue;
            }

            // 3) Anomaly: legacy "Converted" status but record is not converted -> exception
            if (m.Future_Status__c == 'Converted' && !m.Requires_Conversion__c) {
                markException(u, 'Legacy Converted status but record is not converted; needs review.');
                toUpdate.add(u);
                continue;
            }

            // 4) Requires conversion (open Qualified) -> hand off to conversion phase, no status write
            if (m.Requires_Conversion__c) {
                u.Transformation_Result__c = 'Pending Conversion';
                pendingConversion++;
                toUpdate.add(u);
                continue;
            }

            // 5) Standard status remap
            u.Status = m.Future_Status__c;
            if (m.Is_Closed__c) {
                if (String.isNotBlank(m.Closed_Reason_Value__c)) {
                    u.Closed_Reason__c = m.Closed_Reason_Value__c;
                }
                if (ld.Closed_Date_Time__c == null) {
                    u.Closed_Date_Time__c = runAt;
                }
            }
            u.Transformation_Result__c = 'Migrated';
            migrated++;
            toUpdate.add(u);
        }

        // Partial update: failed rows keep Migration_Batch_Id = null (untouched) -> re-run reprocesses them.
        Database.SaveResult[] results = Database.update(toUpdate, false);
        for (Database.SaveResult sr : results) {
            if (!sr.isSuccess()) {
                failures++;
                if (errorSamples.size() < 5) {
                    Database.Error e = sr.getErrors()[0];
                    errorSamples.add(e.getStatusCode() + ': ' + e.getMessage());
                }
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        String summary = 'processed=' + processed + ' migrated=' + migrated
            + ' relabeledConverted=' + relabeledConverted + ' alreadyConverted=' + alreadyConverted
            + ' pendingConversion=' + pendingConversion + ' exceptions=' + exceptions
            + ' failures=' + failures;
        System.debug('Lead migration batch ' + batchId + ' complete. ' + summary);
        List<System_Integration_Log__c> logs = new List<System_Integration_Log__c>();
        logs.add(new System_Integration_Log__c(
            Integration_Name__c = 'Lead Status Migration',
            Operation__c = batchId,
            Error_Date_Time__c = System.now(),
            Error_Message__c = summary.left(255)));
        for (String s : errorSamples) {
            logs.add(new System_Integration_Log__c(
                Integration_Name__c = 'Lead Status Migration',
                Operation__c = batchId + ' FAILURE',
                Error_Date_Time__c = System.now(),
                Error_Message__c = s.left(255)));
        }
        insert logs;
    }

    private void markException(Lead u, String reason) {
        u.Transformation_Result__c = 'Exception';
        u.Exception_Reason__c = reason;
        exceptions++;
    }
}
