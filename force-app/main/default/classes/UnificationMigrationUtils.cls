/**
 * Shared helpers for the SF Unification migration batches.
 *
 * Follows the pattern already proven in this org by LeadStatusMigrationBatch: mapping lives in
 * custom metadata rather than code, every touched row is stamped with the run that touched it,
 * and the run reports what it did rather than writing to the debug log.
 */
public without sharing class UnificationMigrationUtils {

    /** Stage mapping, keyed on the legacy stage name. Loaded once per transaction. */
    private static Map<String, Opportunity_Stage_Mapping__mdt> stageMapCache;

    public static Map<String, Opportunity_Stage_Mapping__mdt> getStageMap() {
        if (stageMapCache == null) {
            stageMapCache = new Map<String, Opportunity_Stage_Mapping__mdt>();
            for (Opportunity_Stage_Mapping__mdt m : [
                SELECT Legacy_Stage__c, Future_Stage__c, Future_Sub_Stage__c,
                       Requires_Application__c, Active__c
                FROM Opportunity_Stage_Mapping__mdt
                WHERE Active__c = true
            ]) {
                if (String.isNotBlank(m.Legacy_Stage__c)) {
                    stageMapCache.put(m.Legacy_Stage__c.toLowerCase(), m);
                }
            }
        }
        return stageMapCache;
    }

    /** Test hook: lets a test supply mappings without depending on deployed metadata records. */
    @TestVisible
    private static void overrideStageMap(Map<String, Opportunity_Stage_Mapping__mdt> injected) {
        stageMapCache = injected;
    }

    /**
     * Stamps the migration marker on a row. Written on every row the batch touches so that
     * reconciliation can count the run and rollback can find it. A null marker means untouched,
     * which is what makes a re-run reprocess exactly the failures.
     */
    public static void stamp(SObject row, String batchId, Datetime runAt) {
        row.put('Migration_Batch_Id__c', batchId);
        row.put('Migration_Date_Time__c', runAt);
    }

    /** Coverage years a run is scoped to, as a bind-friendly set. */
    public static Set<String> parseYears(String csv) {
        Set<String> years = new Set<String>();
        if (String.isBlank(csv)) {
            return years;
        }
        for (String part : csv.split(',')) {
            String trimmed = part.trim();
            if (String.isNotBlank(trimmed)) {
                years.add(trimmed);
            }
        }
        return years;
    }

    /**
     * Running totals carried across batch chunks. Kept as a class rather than loose integers so
     * every batch reports the same shape and the gate report is comparable between phases.
     */
    public class Summary {
        public String batchId;
        public String phase;
        public Datetime startedAt;
        public Integer processed = 0;
        public Integer succeeded = 0;
        public Integer skipped = 0;
        public Integer failed = 0;
        public List<String> errorSamples = new List<String>();

        public Summary(String phase, String batchId) {
            this.phase = phase;
            this.batchId = batchId;
            this.startedAt = System.now();
        }

        /** Keeps a handful of distinct errors; a run that fails 40,000 rows fails for few reasons. */
        public void recordError(Id recordId, String message) {
            failed++;
            if (errorSamples.size() < 20) {
                String sample = (recordId == null ? '(new record)' : String.valueOf(recordId)) + ' :: ' + message;
                if (!errorSamples.contains(sample)) {
                    errorSamples.add(sample);
                }
            }
        }

        public String render() {
            String nl = '\n';
            String out = 'SF Unification migration - ' + phase + nl
                + 'Batch id  : ' + batchId + nl
                + 'Started   : ' + startedAt.format() + nl
                + 'Finished  : ' + System.now().format() + nl + nl
                + 'Processed : ' + processed + nl
                + 'Succeeded : ' + succeeded + nl
                + 'Skipped   : ' + skipped + nl
                + 'Failed    : ' + failed + nl;
            if (!errorSamples.isEmpty()) {
                out += nl + 'Distinct errors (first ' + errorSamples.size() + '):' + nl;
                for (String e : errorSamples) {
                    out += '  - ' + e + nl;
                }
            }
            out += nl + 'Reconcile with:' + nl
                + '  SELECT COUNT() FROM <object> WHERE Migration_Batch_Id__c = \'' + batchId + '\'';
            return out;
        }
    }

    /**
     * Reports the run to the user who started it. Deliberately not System.debug: a migration that
     * only reports into a log nobody reads is a migration nobody can gate on.
     */
    public static void report(Summary s) {
        Messaging.SingleEmailMessage mail = buildReportEmail(s);
        if (Test.isRunningTest()) {
            // Building the message is worth covering; actually sending it is not worth the limit.
            return;
        }
        try {
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail });
        } catch (Exception e) {
            // Reporting must never be the reason a migration phase is considered failed.
        }
    }

    @TestVisible
    private static Messaging.SingleEmailMessage buildReportEmail(Summary s) {
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ UserInfo.getUserEmail() });
        mail.setSubject('[SF Unification] ' + s.phase + ' - ' + s.batchId
            + ' - ' + s.failed + ' failed of ' + s.processed);
        mail.setPlainTextBody(s.render());
        mail.setSaveAsActivity(false);
        return mail;
    }

    /** Processes save results against a summary, keeping the same accounting in every batch. */
    public static void tally(Database.SaveResult[] results, List<SObject> rows, Summary s) {
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                s.succeeded++;
            } else {
                s.recordError(rows[i].Id, results[i].getErrors()[0].getMessage());
            }
        }
    }
}
