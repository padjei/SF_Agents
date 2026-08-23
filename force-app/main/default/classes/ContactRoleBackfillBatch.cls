/**
 * Phase 05 - attaches household members to Opportunities that have none.
 *
 * 52,576 Production Opportunities carry no Contact Role. That matters beyond tidiness: the
 * Opportunity after-save flow refuses the save outright when an Opportunity entering Quoted has no
 * Contact Roles, because the Application it would create would have no participants. Every one of
 * those records is stuck until this runs.
 *
 * Members come from Enrollment Contact Junctions, reached through the Opportunity's Enrollment.
 * Exactly one role is marked primary - Salesforce permits only one, and a household with two people
 * typed 'Primary' would otherwise fail the whole chunk.
 */
public without sharing class ContactRoleBackfillBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    private final String batchId;
    private final Datetime runAt;
    private final Integer fromYear;
    private final Integer toYear;

    @TestVisible
    private UnificationMigrationUtils.Summary summary;

    public ContactRoleBackfillBatch(String batchId, Integer fromYear, Integer toYear) {
        if (String.isBlank(batchId)) {
            throw new ContactRoleException('A batch id is required - it is the only handle rollback has.');
        }
        this.batchId = batchId;
        this.runAt = System.now();
        this.fromYear = fromYear;
        this.toYear = toYear;
        this.summary = new UnificationMigrationUtils.Summary('Phase 05 - Contact Roles', batchId);
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date startDate = Date.newInstance(fromYear, 1, 1);
        Date endDate = Date.newInstance(toYear, 12, 31);
        return Database.getQueryLocator([
            SELECT Id, AccountId
            FROM Opportunity
            WHERE Effective_Date__c >= :startDate
              AND Effective_Date__c <= :endDate
              AND Id NOT IN (SELECT OpportunityId FROM OpportunityContactRole)
            ORDER BY Id
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Opportunity> scope) {
        Set<Id> oppIds = new Map<Id, Opportunity>(scope).keySet();

        // Opportunity -> Enrollment, then Enrollment -> the people it covers.
        Map<Id, Id> oppByEnrollment = new Map<Id, Id>();
        for (Enrollment__c enr : [
            SELECT Id, Opportunity__c FROM Enrollment__c WHERE Opportunity__c IN :oppIds
        ]) {
            oppByEnrollment.put(enr.Id, enr.Opportunity__c);
        }

        Map<Id, List<Enrollment_Contact_Junction__c>> membersByOpp =
            new Map<Id, List<Enrollment_Contact_Junction__c>>();
        if (!oppByEnrollment.isEmpty()) {
            Set<Id> enrIds = oppByEnrollment.keySet();
            for (Enrollment_Contact_Junction__c j : [
                SELECT Id, Enrollment__c, Contact__c, Contact_Type__c
                FROM Enrollment_Contact_Junction__c
                WHERE Enrollment__c IN :enrIds
                  AND Contact__c != null
                ORDER BY Contact_Type__c
            ]) {
                Id oppId = oppByEnrollment.get(j.Enrollment__c);
                if (oppId == null) {
                    continue;
                }
                if (!membersByOpp.containsKey(oppId)) {
                    membersByOpp.put(oppId, new List<Enrollment_Contact_Junction__c>());
                }
                membersByOpp.get(oppId).add(j);
            }
        }

        List<OpportunityContactRole> roles = new List<OpportunityContactRole>();

        for (Opportunity opp : scope) {
            summary.processed++;
            List<Enrollment_Contact_Junction__c> members = membersByOpp.get(opp.Id);

            if (members == null || members.isEmpty()) {
                summary.recordError(opp.Id,
                    'No Enrollment Contact Junction reachable - no household members to attach');
                continue;
            }

            Set<Id> seen = new Set<Id>();
            Boolean primaryAssigned = false;

            for (Enrollment_Contact_Junction__c j : members) {
                if (seen.contains(j.Contact__c)) {
                    // The same person can appear on more than one junction; a Contact may hold only
                    // one role per Opportunity.
                    continue;
                }
                seen.add(j.Contact__c);

                Boolean isPrimary = !primaryAssigned && isPrimaryType(j.Contact_Type__c);
                if (isPrimary) {
                    primaryAssigned = true;
                }
                roles.add(new OpportunityContactRole(
                    OpportunityId = opp.Id,
                    ContactId     = j.Contact__c,
                    IsPrimary     = isPrimary,
                    Role          = toRole(j.Contact_Type__c)
                ));
            }

            // A household with members but none typed primary still needs one, or downstream
            // automation that reads the primary applicant finds nothing.
            if (!primaryAssigned && !roles.isEmpty()) {
                for (Integer i = roles.size() - 1; i >= 0; i--) {
                    if (roles[i].OpportunityId == opp.Id) {
                        roles[i].IsPrimary = true;
                        break;
                    }
                }
            }
        }

        if (!roles.isEmpty()) {
            Database.SaveResult[] results = Database.insert(roles, false);
            UnificationMigrationUtils.tally(results, roles, summary);
        }
    }

    @TestVisible
    private static Boolean isPrimaryType(String contactType) {
        return String.isNotBlank(contactType)
            && contactType.toLowerCase().contains('primary');
    }

    /** Junction contact type to a Contact Role. Anything unrecognised becomes Other, not a guess. */
    @TestVisible
    private static String toRole(String contactType) {
        if (String.isBlank(contactType)) {
            return 'Other';
        }
        String t = contactType.toLowerCase();
        if (t.contains('primary')) {
            return 'Decision Maker';
        }
        if (t.contains('spouse')) {
            return 'Business User';
        }
        if (t.contains('dependent') || t.contains('child')) {
            return 'Other';
        }
        return 'Other';
    }

    public void finish(Database.BatchableContext bc) {
        UnificationMigrationUtils.report(summary);
    }

    public class ContactRoleException extends Exception {}
}
