/**
 * Qualified -> Converted phase of the Lead Status migration (SF Unification).
 *
 * Converts open Qualified Leads (Status='Qualified' AND IsConverted=false) using standard
 * Lead conversion, creating an Account/Contact/Opportunity. Account rule: if the Lead already
 * has a ConvertedAccountId, convert into it; otherwise a new Account is created.
 *
 * Opportunity defaults applied post-conversion: Name = Lead Name, CloseDate = today + 7,
 * StageName = Qualification, Type = Other, Carrier = the Carrier named "Other".
 *
 * IRREVERSIBLE: Lead conversion cannot be undone. Runs as its own signed-off phase, after the
 * (reversible) status migration. Run as the migration user (Bypass_Lead_Automation) with managed
 * automation (Five9/Mailchimp) suppressed via package config. Recommended scope size: 100.
 */
public without sharing class QualifiedConversionBatch implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    public Integer processed = 0, converted = 0, failures = 0;
    public List<String> errorSamples = new List<String>();

    public QualifiedConversionBatch(String batchId) {
        this.batchId = String.isBlank(batchId) ? 'CONV-' + System.now().format('yyyyMMdd-HHmmss') : batchId;
        this.runAt = System.now();
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, ConvertedAccountId
            FROM Lead
            WHERE Status = 'Qualified' AND IsConverted = false
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Lead> scope) {
        // Resolve conversion inputs once per chunk
        String convertedStatus;
        for (LeadStatus ls : [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1]) {
            convertedStatus = ls.MasterLabel;
        }
        Id carrierOtherId;
        for (Carrier__c c : [SELECT Id FROM Carrier__c WHERE Name = 'Other' LIMIT 1]) {
            carrierOtherId = c.Id;
        }

        // 1) Stamp migration-control fields BEFORE conversion (Leads lock on conversion)
        List<Lead> stamps = new List<Lead>();
        for (Lead ld : scope) {
            processed++;
            stamps.add(new Lead(
                Id = ld.Id,
                Legacy_Lead_Status__c = 'Qualified',
                Migration_Batch_Id__c = batchId,
                Migration_Date_Time__c = runAt,
                Transformation_Result__c = 'Converted',
                Reconciliation_Status__c = 'Pending'));
        }
        Database.update(stamps, false);

        // Lead Name for Opportunity naming
        Map<Id, String> leadName = new Map<Id, String>();
        for (Lead ld : scope) leadName.put(ld.Id, ld.Name);

        // 2) Convert WITHOUT the standard Opportunity (it can't satisfy required Opp fields);
        //    we create the Opportunity manually below with all required fields set.
        List<Database.LeadConvert> converts = new List<Database.LeadConvert>();
        for (Lead ld : scope) {
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(ld.Id);
            lc.setConvertedStatus(convertedStatus);
            if (ld.ConvertedAccountId != null) {
                lc.setAccountId(ld.ConvertedAccountId);   // convert into existing Account when present
            }
            lc.setDoNotCreateOpportunity(true);
            converts.add(lc);
        }
        List<Database.LeadConvertResult> results = Database.convertLead(converts, false);

        // 3) Build Opportunities for successes (with required defaults); flag failed Leads
        List<Opportunity> opps = new List<Opportunity>();
        List<Id> oppContactIds = new List<Id>();
        List<Lead> failedLeads = new List<Lead>();
        for (Integer i = 0; i < results.size(); i++) {
            Database.LeadConvertResult r = results[i];
            if (r.isSuccess()) {
                converted++;
                Opportunity o = new Opportunity(
                    Name = leadName.get(converts[i].getLeadId()),
                    AccountId = r.getAccountId(),
                    StageName = 'Qualification',
                    CloseDate = Date.today().addDays(7),
                    Type = 'Other',
                    Opportunity_Sub_Type__c = 'Other');
                if (carrierOtherId != null) o.Carrier_Lookup__c = carrierOtherId;
                opps.add(o);
                oppContactIds.add(r.getContactId());
            } else {
                failures++;
                String msg = r.getErrors()[0].getStatusCode() + ': ' + r.getErrors()[0].getMessage();
                if (errorSamples.size() < 5) errorSamples.add(msg);
                failedLeads.add(new Lead(
                    Id = converts[i].getLeadId(),
                    Transformation_Result__c = 'Exception',
                    Exception_Reason__c = ('Conversion failed: ' + msg).left(255)));
            }
        }
        if (!failedLeads.isEmpty()) Database.update(failedLeads, false);

        // 4) Insert Opportunities, then a primary contact role for each
        if (!opps.isEmpty()) {
            Database.SaveResult[] oppResults = Database.insert(opps, false);
            List<OpportunityContactRole> roles = new List<OpportunityContactRole>();
            for (Integer i = 0; i < oppResults.size(); i++) {
                if (oppResults[i].isSuccess() && oppContactIds[i] != null) {
                    roles.add(new OpportunityContactRole(
                        OpportunityId = oppResults[i].getId(),
                        ContactId = oppContactIds[i],
                        IsPrimary = true));
                }
            }
            if (!roles.isEmpty()) Database.insert(roles, false);
        }
    }

    public void finish(Database.BatchableContext bc) {
        System.debug('Qualified conversion batch ' + batchId + ' complete. processed=' + processed
            + ' converted=' + converted + ' failures=' + failures);
        List<System_Integration_Log__c> logs = new List<System_Integration_Log__c>();
        logs.add(new System_Integration_Log__c(
            Integration_Name__c = 'Qualified Conversion',
            Operation__c = batchId,
            Error_Date_Time__c = System.now(),
            Error_Message__c = ('processed=' + processed + ' converted=' + converted
                + ' failures=' + failures).left(255)));
        for (String s : errorSamples) {
            logs.add(new System_Integration_Log__c(
                Integration_Name__c = 'Qualified Conversion',
                Operation__c = batchId + ' FAILURE',
                Error_Date_Time__c = System.now(),
                Error_Message__c = s.left(255)));
        }
        insert logs;
    }
}
