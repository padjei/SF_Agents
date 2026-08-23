/**
 * Handler class for Yearly_Tracker__c trigger operations.
 * Syncs the most recent Yearly Tracker fields to related Contacts
 * for HubSpot marketing segmentation.
 *
 * Selection Logic:
 * - Primary: Highest Year__c value (most recent coverage year)
 * - Tiebreaker: Most recent LastModifiedDate
 * - No records: Clear all Latest_YT_* fields to null
 */
public class YearlyTrackerTriggerHandler {

    /**
     * Main entry point for trigger operations.
     * Called from YearlyTrackerContactSync trigger after insert/update/delete.
     *
     * @param newRecords List of new/updated Yearly_Tracker__c records (null for delete)
     * @param oldMap Map of old Yearly_Tracker__c records by Id
     * @param isDelete True if this is a delete operation
     */
    public static void syncContactsFromYearlyTrackers(
        List<Yearly_Tracker__c> newRecords,
        Map<Id, Yearly_Tracker__c> oldMap,
        Boolean isDelete
    ) {
        // Collect all affected Account IDs
        Set<Id> accountIds = new Set<Id>();

        if (isDelete && oldMap != null) {
            // For delete, get Account IDs from old records
            for (Yearly_Tracker__c yt : oldMap.values()) {
                if (yt.Account__c != null) {
                    accountIds.add(yt.Account__c);
                }
            }
        } else if (newRecords != null) {
            // For insert/update, get Account IDs from new records
            for (Yearly_Tracker__c yt : newRecords) {
                if (yt.Account__c != null) {
                    accountIds.add(yt.Account__c);
                }
            }
            // Also include old Account IDs in case of reparenting (update)
            if (oldMap != null) {
                for (Yearly_Tracker__c yt : oldMap.values()) {
                    if (yt.Account__c != null) {
                        accountIds.add(yt.Account__c);
                    }
                }
            }
        }

        if (accountIds.isEmpty()) {
            return;
        }

        // Find the most recent Yearly Tracker for each Account
        Map<Id, Yearly_Tracker__c> accountToMostRecentYT = getMostRecentYTByAccount(accountIds);

        // Update all related Contacts
        updateContacts(accountIds, accountToMostRecentYT);
    }

    /**
     * Queries all Yearly Trackers for given Accounts and returns
     * a map of Account ID to the most recent Yearly Tracker.
     *
     * @param accountIds Set of Account IDs to query
     * @return Map of Account ID to most recent Yearly_Tracker__c (null value if none exists)
     */
    public static Map<Id, Yearly_Tracker__c> getMostRecentYTByAccount(Set<Id> accountIds) {
        Map<Id, Yearly_Tracker__c> result = new Map<Id, Yearly_Tracker__c>();

        // Initialize all accounts with null (no YT)
        for (Id accountId : accountIds) {
            result.put(accountId, null);
        }

        // Query all Yearly Trackers for these Accounts, ordered by Year DESC, LastModifiedDate DESC
        List<Yearly_Tracker__c> yearlyTrackers = [
            SELECT Id, Account__c, Year__c, Enrollment_Status__c,
                   Member_Portal_URL__c, Is_Harris_Health__c, LastModifiedDate
            FROM Yearly_Tracker__c
            WHERE Account__c IN :accountIds
            ORDER BY Year__c DESC, LastModifiedDate DESC
        ];

        // For each Account, take the first YT (which is the most recent due to ORDER BY)
        Set<Id> processedAccounts = new Set<Id>();
        for (Yearly_Tracker__c yt : yearlyTrackers) {
            if (!processedAccounts.contains(yt.Account__c)) {
                result.put(yt.Account__c, yt);
                processedAccounts.add(yt.Account__c);
            }
        }

        return result;
    }

    /**
     * Updates all Contacts for the given Accounts with field values
     * from the most recent Yearly Tracker.
     *
     * @param accountIds Set of Account IDs whose Contacts should be updated
     * @param accountToYT Map of Account ID to most recent Yearly_Tracker__c (or null)
     */
    private static void updateContacts(Set<Id> accountIds, Map<Id, Yearly_Tracker__c> accountToYT) {
        // Query all Contacts for affected Accounts
        List<Contact> contacts = [
            SELECT Id, AccountId, Latest_YT_Coverage_Year__c, Latest_YT_Enrollment_Status__c,
                   Latest_YT_Member_Portal_URL__c, Latest_YT_Is_Harris_Health__c
            FROM Contact
            WHERE AccountId IN :accountIds
        ];

        if (contacts.isEmpty()) {
            return;
        }

        List<Contact> contactsToUpdate = new List<Contact>();

        for (Contact c : contacts) {
            Yearly_Tracker__c yt = accountToYT.get(c.AccountId);

            // Get new values (null if no YT exists)
            String newCoverageYear = (yt != null) ? yt.Year__c : null;
            String newEnrollmentStatus = (yt != null) ? yt.Enrollment_Status__c : null;
            String newMemberPortalURL = (yt != null) ? yt.Member_Portal_URL__c : null;
            Boolean newIsHarrisHealth = (yt != null) ? yt.Is_Harris_Health__c : false;

            // Check if any value has changed to avoid unnecessary DML
            Boolean hasChanged =
                c.Latest_YT_Coverage_Year__c != newCoverageYear ||
                c.Latest_YT_Enrollment_Status__c != newEnrollmentStatus ||
                c.Latest_YT_Member_Portal_URL__c != newMemberPortalURL ||
                c.Latest_YT_Is_Harris_Health__c != newIsHarrisHealth;

            if (hasChanged) {
                c.Latest_YT_Coverage_Year__c = newCoverageYear;
                c.Latest_YT_Enrollment_Status__c = newEnrollmentStatus;
                c.Latest_YT_Member_Portal_URL__c = newMemberPortalURL;
                c.Latest_YT_Is_Harris_Health__c = newIsHarrisHealth;
                contactsToUpdate.add(c);
            }
        }

        if (!contactsToUpdate.isEmpty()) {
            update contactsToUpdate;
        }
    }
}