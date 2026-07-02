# Salesforce Security Analysis Checklist

## Critical Security Controls

### SOQL Injection
Risk: User input concatenated into dynamic SOQL
Detection: `Database.query('SELECT ... WHERE ' + userInput)`
Fix: Use bind variables `WHERE Name = :userInput`

### CRUD/FLS Enforcement
Risk: Apex DML/SOQL bypasses field-level security
Detection: DML without `isCreateable()`/`isAccessible()` check
Fix: Use `Security.stripInaccessible()` or explicit Schema checks

### Sharing Model Violations
Risk: `without sharing` exposes records across data boundaries
Detection: `without sharing` without documented justification
Fix: Use `with sharing` by default; document `without sharing` use

### XSS in LWC/VF
Risk: Unescaped user data rendered in HTML
Detection: `innerHTML`, `{!variable}` in raw HTML contexts in Visualforce
Fix: Use `{variable}` (auto-escaped) in LWC; `{!HTMLENCODE(var)}` in VF

### Open Redirect
Risk: `PageReference` constructed from user-controlled URL
Detection: `new PageReference(userInput)`
Fix: Whitelist valid domains; validate URL before redirect

## Org-Level Security Checklist

### Users & Profiles
- [ ] Minimum profiles — most users on a standard profile with Permission Sets
- [ ] No `Modify All Data` on non-system-admin profiles
- [ ] No `View All Data` on end-user profiles
- [ ] MFA enforced for all users (check via Health Check API)
- [ ] Session timeout ≤ 12 hours
- [ ] IP restrictions on sensitive admin profiles

### Connected Apps
- [ ] Refresh token policy set (not "Refresh token is valid until revoked")
- [ ] IP restrictions where possible
- [ ] Least-privilege OAuth scopes (not `full` or `api`)
- [ ] No connected apps with `Admin approved users are pre-authorized` without review

### Certificates & Keys
- [ ] Self-signed certificates expire tracked
- [ ] No certificates expired
- [ ] Named Credentials used (not hardcoded endpoints with credentials)

### Communities / Experience Cloud
- [ ] Guest user profile has minimal object/field access
- [ ] Guest user sharing rules reviewed
- [ ] No `Allow Guest User Access` on sensitive custom objects

## OWASP Top 10 Mapping for Salesforce

| OWASP Category | Salesforce Context |
|----------------|-------------------|
| A01 Broken Access Control | Missing `with sharing`, CRUD/FLS bypass |
| A02 Crypto Failures | Hardcoded keys, unencrypted sensitive fields |
| A03 Injection | SOQL injection, formula injection |
| A04 Insecure Design | Overly permissive sharing rules |
| A05 Security Misconfiguration | OWD too permissive, Connected App misconfiguration |
| A06 Vulnerable Components | Outdated managed packages |
| A07 Auth Failures | No MFA, weak session policy |
| A08 Software Integrity | Unsigned packages, unreviewed code |
| A09 Logging Failures | No audit trail for sensitive operations |
| A10 SSRF | Callouts to user-controlled URLs |

## Security SOQL Queries

```soql
-- Check admin users
SELECT Id, Name, Profile.Name FROM User 
WHERE Profile.PermissionsModifyAllData = true AND IsActive = true

-- Check session settings (query via Tooling API)
SELECT SessionTimeout, RequireHttps, EnableSmsVerification FROM SecuritySettings

-- Check guest user permissions
SELECT Id, Name FROM Profile WHERE UserType = 'Guest'
```
