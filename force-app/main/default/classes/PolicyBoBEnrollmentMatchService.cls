/**
 * Resolves a Book of Business row to the Enrollment that issued its coverage.
 *
 * Four keys, tried strictest first. The published spec numbers them 1-4 with policy number last,
 * because in Production Enrollment.Policy_Identifier__c is empty and the pass cannot fire. That
 * numbering is a statement about data, not about precedence - policy number is the most precise
 * key available, so it is evaluated first here. Running it last would let the account-and-year
 * heuristic claim a row that an exact policy number would have matched differently.
 *
 * Nothing is guessed. A row that reaches more than one candidate Enrollment after the coverage-year
 * tie-break is an exception, not a best guess, because a wrong link to issued coverage is worse
 * than no link at all.
 */
public without sharing class PolicyBoBEnrollmentMatchService {

    public static final String M_EXISTING   = 'Existing Link';
    public static final String M_POLICY_NUM = 'Policy Number';
    public static final String M_OPPTY      = 'Opportunity';
    public static final String M_CONTACT    = 'Contact-Account-Year';
    public static final String M_IDENTITY   = 'Member-Identity-Year';
    public static final String M_UNMATCHED  = 'Unmatched';

    public static final String X_NO_CONTACT     = 'No Contact Match';
    public static final String X_NO_ACCT_ENROLL = 'No Account Enrollment';
    public static final String X_AMBIG_YEAR     = 'Ambiguous Year';
    public static final String X_NO_YEAR        = 'No Year Match';
    public static final String X_NO_IDENTITY    = 'No Member Identity';
    public static final String X_AMBIG_CONTACT  = 'Ambiguous Contact';

    public class Match {
        public Id enrollmentId;
        public String method = M_UNMATCHED;
        public String exceptionReason;

        public Boolean matched() {
            return enrollmentId != null;
        }
    }

    /**
     * Everything the passes need, gathered in bulk so match() itself performs no SOQL and can be
     * called row by row inside a batch chunk.
     */
    public class Context {
        public Map<String, List<Enrollment__c>> byPolicyIdentifier = new Map<String, List<Enrollment__c>>();
        public Map<Id, List<Enrollment__c>> byOpportunity          = new Map<Id, List<Enrollment__c>>();
        public Map<Id, List<Enrollment__c>> byAccount              = new Map<Id, List<Enrollment__c>>();
        public Map<Id, Id> accountByContact                        = new Map<Id, Id>();
        public Map<String, Set<Id>> contactIdsByIdentity           = new Map<String, Set<Id>>();
    }

    /**
     * Name plus date of birth. Name alone is deliberately not a key - the requirement is that
     * uncertain records are excluded rather than linked, and two members sharing a surname on the
     * same account is common enough that name-only matching would manufacture wrong links.
     */
    public static String identityKey(String firstName, String lastName, Date dob) {
        if (String.isBlank(firstName) || String.isBlank(lastName) || dob == null) {
            return null;
        }
        return firstName.trim().toLowerCase() + '|' + lastName.trim().toLowerCase() + '|' + String.valueOf(dob);
    }

    public static Context buildContext(List<Book_of_Business__c> rows) {
        Context ctx = new Context();

        Set<String> policyNumbers = new Set<String>();
        Set<Id> oppIds            = new Set<Id>();
        Set<Id> contactIds        = new Set<Id>();
        Set<String> lastNames     = new Set<String>();

        for (Book_of_Business__c bob : rows) {
            if (String.isNotBlank(bob.Policy_Number__c)) {
                policyNumbers.add(bob.Policy_Number__c.trim());
            }
            if (bob.Opportunity__c != null) {
                oppIds.add(bob.Opportunity__c);
            }
            if (bob.Contact__c != null) {
                contactIds.add(bob.Contact__c);
            }
            if (String.isNotBlank(bob.Member_Last_Name__c) && bob.Member_DOB__c != null) {
                lastNames.add(bob.Member_Last_Name__c.trim());
            }
        }

        // Contacts reachable two ways: the direct lookup, and member identity. Both resolve to an
        // Account, which is the only field populated on every Enrollment.
        Set<Id> accountIds = new Set<Id>();
        for (Contact c : [
            SELECT Id, AccountId, FirstName, LastName, Birthdate
            FROM Contact
            WHERE (Id IN :contactIds)
               OR (LastName IN :lastNames AND Birthdate != null)
        ]) {
            if (c.AccountId == null) {
                continue;
            }
            ctx.accountByContact.put(c.Id, c.AccountId);
            accountIds.add(c.AccountId);

            String key = identityKey(c.FirstName, c.LastName, c.Birthdate);
            if (key != null) {
                if (!ctx.contactIdsByIdentity.containsKey(key)) {
                    ctx.contactIdsByIdentity.put(key, new Set<Id>());
                }
                ctx.contactIdsByIdentity.get(key).add(c.Id);
            }
        }

        for (Enrollment__c e : [
            SELECT Id, Account__c, Opportunity__c, Coverage_Year__c, Policy_Identifier__c
            FROM Enrollment__c
            WHERE Account__c IN :accountIds
               OR Opportunity__c IN :oppIds
               OR Policy_Identifier__c IN :policyNumbers
        ]) {
            if (String.isNotBlank(e.Policy_Identifier__c)) {
                String pk = e.Policy_Identifier__c.trim().toLowerCase();
                if (!ctx.byPolicyIdentifier.containsKey(pk)) {
                    ctx.byPolicyIdentifier.put(pk, new List<Enrollment__c>());
                }
                ctx.byPolicyIdentifier.get(pk).add(e);
            }
            if (e.Opportunity__c != null) {
                if (!ctx.byOpportunity.containsKey(e.Opportunity__c)) {
                    ctx.byOpportunity.put(e.Opportunity__c, new List<Enrollment__c>());
                }
                ctx.byOpportunity.get(e.Opportunity__c).add(e);
            }
            if (e.Account__c != null) {
                if (!ctx.byAccount.containsKey(e.Account__c)) {
                    ctx.byAccount.put(e.Account__c, new List<Enrollment__c>());
                }
                ctx.byAccount.get(e.Account__c).add(e);
            }
        }

        return ctx;
    }

    public static Match match(Book_of_Business__c bob, Context ctx) {
        Match m = new Match();

        // Never overwrite a link somebody already made. These are excluded from rollback for the
        // same reason - the migration did not create them.
        if (bob.Enrollment__c != null) {
            m.enrollmentId = bob.Enrollment__c;
            m.method = M_EXISTING;
            return m;
        }

        // Pass A - policy number. Exact, and the only key populated on every source row.
        if (String.isNotBlank(bob.Policy_Number__c)) {
            Enrollment__c hit = narrow(
                ctx.byPolicyIdentifier.get(bob.Policy_Number__c.trim().toLowerCase()),
                bob.Effective_Date__c, m);
            if (hit != null) {
                return matchedAs(m, hit, M_POLICY_NUM);
            }
        }

        // Pass B - Opportunity. Unambiguous where it fires; it fires on three rows in Production.
        if (bob.Opportunity__c != null) {
            Enrollment__c hit = narrow(ctx.byOpportunity.get(bob.Opportunity__c), bob.Effective_Date__c, m);
            if (hit != null) {
                return matchedAs(m, hit, M_OPPTY);
            }
        }

        // Pass C - the Contact lookup, through its Account.
        if (bob.Contact__c != null) {
            Id acctId = ctx.accountByContact.get(bob.Contact__c);
            if (acctId != null) {
                Enrollment__c hit = narrow(ctx.byAccount.get(acctId), bob.Effective_Date__c, m);
                if (hit != null) {
                    return matchedAs(m, hit, M_CONTACT);
                }
                if (m.exceptionReason == null) {
                    m.exceptionReason = X_NO_ACCT_ENROLL;
                }
            }
        }

        // Pass D - member identity. Where the volume is, and where most of it dies.
        String key = identityKey(bob.Member_First_Name__c, bob.Member_Last_Name__c, bob.Member_DOB__c);
        if (key == null) {
            if (m.exceptionReason == null) {
                m.exceptionReason = X_NO_IDENTITY;
            }
        } else {
            Set<Id> identityContacts = ctx.contactIdsByIdentity.get(key);
            Set<Id> accts = new Set<Id>();
            if (identityContacts != null) {
                for (Id cid : identityContacts) {
                    Id a = ctx.accountByContact.get(cid);
                    if (a != null) {
                        accts.add(a);
                    }
                }
            }
            if (accts.isEmpty()) {
                if (m.exceptionReason == null) {
                    m.exceptionReason = X_NO_CONTACT;
                }
            } else if (accts.size() > 1) {
                // The same person on two Accounts. A guess here picks somebody's coverage at random.
                m.exceptionReason = X_AMBIG_CONTACT;
            } else {
                Id acctId = new List<Id>(accts)[0];
                Enrollment__c hit = narrow(ctx.byAccount.get(acctId), bob.Effective_Date__c, m);
                if (hit != null) {
                    return matchedAs(m, hit, M_IDENTITY);
                }
                if (m.exceptionReason == null) {
                    m.exceptionReason = X_NO_ACCT_ENROLL;
                }
            }
        }

        if (m.exceptionReason == null) {
            m.exceptionReason = X_NO_CONTACT;
        }
        m.method = M_UNMATCHED;
        return m;
    }

    private static Match matchedAs(Match m, Enrollment__c hit, String method) {
        m.enrollmentId = hit.Id;
        m.method = method;
        m.exceptionReason = null;
        return m;
    }

    /**
     * Reduces a candidate set to one Enrollment using the coverage year, or reports why it could not.
     * A single candidate needs no tie-break; anything else does, and a row with no effective date
     * has nothing to tie-break on.
     */
    private static Enrollment__c narrow(List<Enrollment__c> candidates, Date effectiveDate, Match m) {
        if (candidates == null || candidates.isEmpty()) {
            return null;
        }
        if (candidates.size() == 1) {
            return candidates[0];
        }
        if (effectiveDate == null) {
            m.exceptionReason = X_NO_YEAR;
            return null;
        }
        String year = String.valueOf(effectiveDate.year());
        List<Enrollment__c> hits = new List<Enrollment__c>();
        for (Enrollment__c e : candidates) {
            if (year.equals(e.Coverage_Year__c)) {
                hits.add(e);
            }
        }
        if (hits.isEmpty()) {
            m.exceptionReason = X_NO_YEAR;
            return null;
        }
        if (hits.size() > 1) {
            m.exceptionReason = X_AMBIG_YEAR;
            return null;
        }
        return hits[0];
    }
}
