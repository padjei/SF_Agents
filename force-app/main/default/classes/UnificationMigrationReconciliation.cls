/**
 * Produces the pre- and post-remediation reports the guide requires, and the reconciliation that
 * has to balance before a phase is signed off:
 *
 *     successfully processed + valid exclusions + exceptions = total evaluated
 *
 * Read-only. It never writes, so it can be run at any point - before a phase to establish the
 * baseline, after it to prove what moved, and again later to show nothing drifted.
 *
 * Counts come from the database rather than from a batch's own tally, deliberately. A batch that
 * miscounts would otherwise report itself as balanced.
 */
public without sharing class UnificationMigrationReconciliation {

    /** One line of a breakdown - a label and its count. */
    public class Line {
        public String label;
        public Integer count;
        public Line(String label, Integer count) {
            this.label = label;
            this.count = count;
        }
    }

    public class Report {
        public String batchId;
        public Datetime takenAt = System.now();
        public Integer totalEvaluated = 0;
        public Integer processed = 0;
        public Integer exclusions = 0;
        public Integer exceptions = 0;
        public Integer opportunitiesCreated = 0;
        public Integer productsCreated = 0;
        public Integer lineItemsCreated = 0;
        public Integer opportunitiesWithoutProduct = 0;
        public Integer opportunitiesWithoutContactRole = 0;
        public Integer enrollmentsStillOrphaned = 0;
        public List<Line> byStage = new List<Line>();
        public List<Line> byCoverageYear = new List<Line>();
        public List<Line> byCloseDisposition = new List<Line>();

        public Boolean balances() {
            return (processed + exclusions + exceptions) == totalEvaluated;
        }

        public String render() {
            String nl = '\n';
            String out = 'SF Unification - reconciliation' + nl
                + 'Batch id : ' + batchId + nl
                + 'Taken    : ' + takenAt.format() + nl + nl
                + 'Total evaluated              : ' + totalEvaluated + nl
                + 'Successfully processed       : ' + processed + nl
                + 'Valid exclusions             : ' + exclusions + nl
                + 'Exceptions                   : ' + exceptions + nl
                + 'Reconciles                   : ' + (balances() ? 'YES' : 'NO - investigate before proceeding') + nl + nl
                + 'Opportunities created        : ' + opportunitiesCreated + nl
                + 'Products created             : ' + productsCreated + nl
                + 'Line items created           : ' + lineItemsCreated + nl + nl
                + 'Gate checks (each must be 0 before the next phase)' + nl
                + '  Opportunities with no product      : ' + opportunitiesWithoutProduct + nl
                + '  Opportunities with no Contact Role : ' + opportunitiesWithoutContactRole + nl
                + '  Enrollments still orphaned         : ' + enrollmentsStillOrphaned + nl;
            out += renderLines('By stage', byStage);
            out += renderLines('By coverage year', byCoverageYear);
            out += renderLines('Closed Lost by disposition', byCloseDisposition);
            return out;
        }

        private String renderLines(String heading, List<Line> lines) {
            if (lines.isEmpty()) {
                return '';
            }
            String out = '\n' + heading + '\n';
            for (Line l : lines) {
                out += '  ' + l.label.rightPad(38) + l.count + '\n';
            }
            return out;
        }
    }

    /**
     * Everything a run touched, plus the gate checks for the phase that follows it.
     *
     * @param batchId       the run to report on
     * @param totalEvaluated the population the run was pointed at, from the pre-run baseline
     * @param exclusions    records deliberately not processed - skipped, not failed
     * @param exceptions    records that could not be processed and need business action
     */
    public static Report forRun(String batchId, Integer totalEvaluated, Integer exclusions, Integer exceptions) {
        Report r = new Report();
        r.batchId = batchId;
        r.totalEvaluated = totalEvaluated == null ? 0 : totalEvaluated;
        r.exclusions = exclusions == null ? 0 : exclusions;
        r.exceptions = exceptions == null ? 0 : exceptions;

        String bid = batchId;
        r.opportunitiesCreated = [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = :bid];
        r.productsCreated      = [SELECT COUNT() FROM Product2 WHERE Migration_Batch_Id__c = :bid];
        r.lineItemsCreated     = [SELECT COUNT() FROM OpportunityLineItem WHERE Migration_Batch_Id__c = :bid];
        r.processed            = r.opportunitiesCreated + r.productsCreated + r.lineItemsCreated;

        // Gate checks, scoped to what this run touched.
        r.opportunitiesWithoutProduct = [
            SELECT COUNT() FROM Opportunity
            WHERE Migration_Batch_Id__c = :bid
              AND Active_ACA_Product_Count__c = 0
              AND Active_Medicare_Product_Count__c = 0
              AND Active_Ancillary_Product_Count__c = 0
        ];
        r.opportunitiesWithoutContactRole = [
            SELECT COUNT() FROM Opportunity
            WHERE Migration_Batch_Id__c = :bid
              AND Id NOT IN (SELECT OpportunityId FROM OpportunityContactRole)
        ];
        r.enrollmentsStillOrphaned = [
            SELECT COUNT() FROM Enrollment__c WHERE Opportunity__c = null
        ];

        for (AggregateResult ar : [
            SELECT StageName s, COUNT(Id) c FROM Opportunity
            WHERE Migration_Batch_Id__c = :bid GROUP BY StageName
        ]) {
            r.byStage.add(new Line(labelOf(ar.get('s')), (Integer) ar.get('c')));
        }
        for (AggregateResult ar : [
            SELECT Coverage_Year__c y, COUNT(Id) c FROM Opportunity
            WHERE Migration_Batch_Id__c = :bid GROUP BY Coverage_Year__c
        ]) {
            r.byCoverageYear.add(new Line(labelOf(ar.get('y')), (Integer) ar.get('c')));
        }
        for (AggregateResult ar : [
            SELECT Close_Disposition__c d, COUNT(Id) c FROM Opportunity
            WHERE Migration_Batch_Id__c = :bid AND StageName = 'Closed Lost'
            GROUP BY Close_Disposition__c
        ]) {
            r.byCloseDisposition.add(new Line(labelOf(ar.get('d')), (Integer) ar.get('c')));
        }
        return r;
    }

    /** Baseline taken before a run, so the post-run report has something to reconcile against. */
    public static Report baseline(Integer fromYear, Integer toYear) {
        Report r = new Report();
        r.batchId = '(baseline)';
        Date startDate = Date.newInstance(fromYear, 1, 1);
        Date endDate = Date.newInstance(toYear, 12, 31);

        r.totalEvaluated = [
            SELECT COUNT() FROM Opportunity
            WHERE Effective_Date__c >= :startDate AND Effective_Date__c <= :endDate
        ];
        r.opportunitiesWithoutProduct = [
            SELECT COUNT() FROM Opportunity
            WHERE Effective_Date__c >= :startDate AND Effective_Date__c <= :endDate
              AND Active_ACA_Product_Count__c = 0
              AND Active_Medicare_Product_Count__c = 0
              AND Active_Ancillary_Product_Count__c = 0
        ];
        r.opportunitiesWithoutContactRole = [
            SELECT COUNT() FROM Opportunity
            WHERE Effective_Date__c >= :startDate AND Effective_Date__c <= :endDate
              AND Id NOT IN (SELECT OpportunityId FROM OpportunityContactRole)
        ];
        r.enrollmentsStillOrphaned = [SELECT COUNT() FROM Enrollment__c WHERE Opportunity__c = null];
        return r;
    }

    private static String labelOf(Object value) {
        return value == null ? '(blank)' : String.valueOf(value);
    }

    /** Sends the report to whoever ran it, matching how the batches report. */
    public static void email(Report r) {
        if (Test.isRunningTest()) {
            return;
        }
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ UserInfo.getUserEmail() });
        mail.setSubject('[SF Unification] Reconciliation - ' + r.batchId
            + (r.balances() ? ' - balanced' : ' - DOES NOT BALANCE'));
        mail.setPlainTextBody(r.render());
        mail.setSaveAsActivity(false);
        try {
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail });
        } catch (Exception e) {
            // Reporting must never be the reason a phase is considered failed.
        }
    }
}
