/**
 * Lead remediation - creates the missing annual Opportunity for a Lead whose sales journey is real
 * but invisible, and routes everything else to the exception report.
 *
 * The governing rule is the guide's: an Opportunity is created only where successful contact can be
 * validated. First_Contact_Date__c is that evidence. Without it there is no journey to represent,
 * regardless of status.
 *
 * Treatment by status:
 *   Qualified     - contacted, so create an open Opportunity at Discovery - Contacted.
 *   Disqualified  - contacted AND a disqualification reason that maps to an approved closure, so
 *                   create a Closed Lost Opportunity carrying that disposition and reason.
 *                   81% of Production's disqualified Leads carry no reason at all; those are
 *                   exceptions, not Opportunities.
 *   Follow Up     - never converted on status alone. The guide maps these to In Cadence.
 *   Exhausted     - reached the dial threshold with no successful contact. No Opportunity.
 *
 * Close dispositions and reasons are the deployed set, confirmed 18 Aug in preference to the list in
 * the guide. A reason with no approved equivalent is an exception rather than a near-enough match.
 */
public without sharing class LeadToOpportunityBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Integer dialThreshold;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    /**
     * Disqualification reason to the approved Close Disposition and Close Reason.
     * "No part A and/or B" is deliberately absent: it describes Medicare enrolment status and has no
     * equivalent in the approved Not Eligible reasons, so it goes to the exception report rather than
     * being forced into the nearest-looking value.
     */
    private static final Map<String, List<String>> CLOSURE_BY_REASON = new Map<String, List<String>>{
        'no sep'                      => new List<String>{ 'Not Eligible',   'No available SEP' },
        'undocumented or daca'        => new List<String>{ 'Not Eligible',   'DACA' },
        'us citizen under 150% fpl'   => new List<String>{ 'Not Eligible',   'US Citizen Income Below 100% FPIL' },
        'has employer coverage'       => new List<String>{ 'Other Coverage', 'Employer' },
        'has medicaid'                => new List<String>{ 'Other Coverage', 'Medicaid' }
    };

    public LeadToOpportunityBatch(String batchId, Integer dialThreshold) {
        if (String.isBlank(batchId)) {
            throw new LeadMigrationException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.dialThreshold = (dialThreshold == null ? 0 : dialThreshold);
        this.summary = new UnificationMigrationUtils.Summary('Lead remediation - Opportunity creation', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Converted Leads are validated by a separate pass; New and In Progress have no journey yet.
        return Database.getQueryLocator([
            SELECT Id, Status, Company, LastName, FirstName, ConvertedAccountId, ConvertedContactId,
                   Disqualification_Reason__c, Number_of_Attempts__c, First_Contact_Date__c,
                   LeadSource, OwnerId, CreatedDate
            FROM Lead
            WHERE IsConverted = false
              AND Status IN ('Qualified', 'Disqualified', 'Follow Up')
              AND Id NOT IN (SELECT Source_Lead__c FROM Opportunity WHERE Source_Lead__c != null)
            ORDER BY Status, CreatedDate
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Lead> scope) {
        // Eligibility first. Nothing is converted until it has earned an Opportunity, because
        // conversion is irreversible and the guide forbids converting on status alone.
        List<Lead> eligible = new List<Lead>();
        List<Opportunity> shells = new List<Opportunity>();

        for (Lead ld : scope) {
            summary.processed++;

            // Follow Up stays In Cadence.
            if (ld.Status == 'Follow Up') {
                summary.skipped++;
                continue;
            }

            // Successful contact is the whole test. Without it there is no journey, and a Lead at or
            // past the dial threshold is Exhausted rather than an Opportunity.
            if (ld.First_Contact_Date__c == null) {
                summary.skipped++;
                continue;
            }

            Opportunity opp = new Opportunity(
                Name           = buildName(ld),
                CloseDate      = Date.today(),
                LeadSource     = ld.LeadSource,
                OwnerId        = ld.OwnerId,
                Source_Lead__c = ld.Id
            );

            if (ld.Status == 'Qualified') {
                opp.StageName = 'Discovery';
                opp.Opportunity_Sub_Stage__c = 'Contacted';
            } else {
                List<String> closure = resolveClosure(ld.Disqualification_Reason__c);
                if (closure == null) {
                    summary.recordError(ld.Id, String.isBlank(ld.Disqualification_Reason__c)
                        ? 'Disqualified with no reason recorded - cannot assign a Close Reason'
                        : 'Disqualification reason has no approved closure: ' + ld.Disqualification_Reason__c);
                    continue;
                }
                opp.StageName = 'Closed Lost';
                opp.Close_Disposition__c = closure[0];
                opp.Loss_Reason__c = closure[1];
            }

            UnificationMigrationUtils.stamp(opp, batchId, runAt);
            eligible.add(ld);
            shells.add(opp);
        }

        if (eligible.isEmpty()) {
            return;
        }

        // Convert, so the household and person exist. The Opportunity is built here rather than by
        // the conversion, because conversion cannot set stage, sub-stage or closure.
        String convertedStatus = getConvertedStatus();
        List<Database.LeadConvert> converts = new List<Database.LeadConvert>();
        for (Lead ld : eligible) {
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(ld.Id);
            lc.setConvertedStatus(convertedStatus);
            lc.setDoNotCreateOpportunity(true);
            converts.add(lc);
        }
        Database.LeadConvertResult[] convertResults = Database.convertLead(converts, false);

        List<Opportunity> toCreate = new List<Opportunity>();
        List<Id> contactIds = new List<Id>();
        for (Integer i = 0; i < convertResults.size(); i++) {
            if (!convertResults[i].isSuccess()) {
                summary.recordError(eligible[i].Id,
                    'Lead conversion failed: ' + convertResults[i].getErrors()[0].getMessage());
                continue;
            }
            Opportunity opp = shells[i];
            opp.AccountId = convertResults[i].getAccountId();
            toCreate.add(opp);
            contactIds.add(convertResults[i].getContactId());
        }
        if (toCreate.isEmpty()) {
            return;
        }

        Database.SaveResult[] results = Database.insert(toCreate, false);
        UnificationMigrationUtils.tally(results, toCreate, summary);

        // Contact Roles, so the person is attached to the journey.
        List<OpportunityContactRole> roles = new List<OpportunityContactRole>();
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess() && contactIds[i] != null) {
                roles.add(new OpportunityContactRole(
                    OpportunityId = results[i].getId(),
                    ContactId     = contactIds[i],
                    IsPrimary     = true,
                    Role          = 'Decision Maker'
                ));
            }
        }
        if (!roles.isEmpty()) {
            Database.insert(roles, false);
        }
    }

    /** The org's own converted status, rather than a hardcoded label that may not exist here. */
    private String getConvertedStatus() {
        if (String.isNotBlank(convertedStatusCache)) {
            return convertedStatusCache;
        }
        List<LeadStatus> statuses = [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1];
        convertedStatusCache = statuses.isEmpty() ? 'Closed - Converted' : statuses[0].MasterLabel;
        return convertedStatusCache;
    }
    private String convertedStatusCache;
    @TestVisible
    private List<String> resolveClosure(String disqualificationReason) {
        if (String.isBlank(disqualificationReason)) {
            return null;
        }
        return CLOSURE_BY_REASON.get(disqualificationReason.trim().toLowerCase());
    }

    @TestVisible
    private static String buildName(Lead ld) {
        String who = String.isNotBlank(ld.Company)
            ? ld.Company
            : (String.isNotBlank(ld.FirstName) ? ld.FirstName + ' ' : '') + ld.LastName;
        return (who + ' - ' + String.valueOf(Date.today().year())).abbreviate(120);
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class LeadMigrationException extends Exception {}
}
