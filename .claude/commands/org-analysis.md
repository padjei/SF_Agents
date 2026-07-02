---
description: Run a full Salesforce org security, quality, and scalability analysis
---

Run a comprehensive analysis of the connected Salesforce org using the `org-analysis` sub-agent. Cover all of the following domains:

**Security:**
- Users with Modify All Data / View All Data / Manage Users permissions
- Expired/inactive users and users with no recent login (90+ days)
- Connected app security — refresh token policy, OAuth scopes, MFA requirements
- Apex SOQL injection vulnerabilities, missing `with sharing`, hardcoded IDs

**Code Quality (PMD-equivalent):**
- SOQL in loops (AvoidSoqlInLoops)
- DML in loops (AvoidDmlInLoops)
- Missing CRUD/FLS checks (ApexCRUDViolation)
- Empty catch blocks, dead code, System.debug in production
- Trigger handler pattern compliance

**Test Coverage:**
- Org-wide coverage percentage
- Per-class coverage table (flag <85%)
- Test classes with seeAllData=true or no assertions
- Trigger test coverage

**Metadata Version & Technical Debt:**
- All metadata below API version 50.0
- Active Process Builders and Workflow Rules (deprecated)
- Orphaned/unused metadata

**Scalability:**
- Record counts on large objects
- Governor limit hotspots in Apex
- Integration/callout risks

Save the complete report to `reports/output/org-analysis-{date}.md` following the template in `reports/org-analysis-report.md`.

$ARGUMENTS
