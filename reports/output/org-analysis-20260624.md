# Salesforce Org Analysis Report

**Org**: sfdcdev — nextgencloudrevcloudllc-dev-ed.develop.my.salesforce.com  
**Analysis Date**: 2026-06-24  
**Analyst**: Claude Org Analysis Agent (claude-opus-4-8)  
**API Version**: 67.0  
**Report Version**: 1.0  

---

## Table of Contents
1. Executive Summary
2. Org Health Score
3. Critical Security Findings
4. High Priority Findings
5. Medium Priority Findings
6. Low Priority / Informational
7. Apex Test Coverage
8. Metadata Version Inventory
9. Deprecated Automation Inventory
10. Scalability Risk Assessment
11. Connected App & Integration Review
12. Remediation Roadmap

---

## 1. Executive Summary

This org is a **Salesforce Revenue Cloud / Revenue Lifecycle Management (RLM)** developer edition running OmniStudio (v262, Summer 2026). The custom code footprint is small (10 non-managed Apex classes), but several critical issues were identified: two controllers completely lack test coverage and sharing declarations, four Named Credentials have null endpoints rendering their integrations non-functional, and the sole integration service user has not logged in for over 370 days.

The managed package component (408 total Apex classes, 100 Flows, 4 Triggers — all OmniStudio) represents the majority of the codebase and is maintained by Salesforce. This report focuses on custom/org-specific code and configuration.

**Top 3 Immediate Actions Required:**
1. Add `with sharing` keyword and test classes to `CreateContractController` and `UpdateContractController`
2. Configure or remove the 4 Named Credentials with null endpoints
3. Review and deactivate or rotate the stale Integration User credential (370+ days since last login)

---

## 2. Org Health Score

| Category | Score | Status |
|----------|-------|--------|
| Security | 5/10 | 🟡 Fair |
| Code Quality | 5/10 | 🟡 Fair |
| Test Coverage | 4/10 | 🔴 Poor |
| Metadata Hygiene | 7/10 | 🟢 Good |
| Scalability | 8/10 | 🟢 Good |
| **Overall** | **5.8/10** | 🟡 Fair |

**Scoring**: 1-4 = Poor, 5-6 = Fair, 7-8 = Good, 9-10 = Excellent

---

## 3. Critical Security Findings

### SF-SEC-001: Missing `with sharing` on AuraEnabled Controllers

| Field | Value |
|-------|-------|
| Severity | Critical |
| Category | Security / Sharing |
| Affected Components | `CreateContractController`, `UpdateContractController` |
| API Versions | 57 (both) |
| Discovery Method | Static Analysis |

**Description**: Both CLM contract controllers are declared as `public class` with no sharing keyword. In Salesforce Apex, omitting the keyword means the class runs in system context (without sharing). Since these are `@AuraEnabled` controllers callable from UI components, any user who can invoke them will query/modify records bypassing the org's sharing model — potentially exposing records from other users or business units.

**Evidence**:
```apex
// CreateContractController.cls
public class CreateContractController {
    @AuraEnabled
    public static List<String> getCreatedRecord(String sourceRecordId, Boolean autoDocgen) {
        // No CRUD/FLS check — runs in system context
        List<Contract> contractName = [SELECT Name FROM Contract WHERE Id =:objOutput.data[0]];
```

**Recommended Fix**:
```apex
public with sharing class CreateContractController {
    @AuraEnabled
    public static List<String> getCreatedRecord(String sourceRecordId, Boolean autoDocgen) {
        // Add input validation
        if (String.isBlank(sourceRecordId)) throw new AuraHandledException('sourceRecordId required');
```

**Effort**: Low (1 hour — add keyword + basic validation)

---

### SF-SEC-002: All 4 Named Credentials Have Null Endpoints

| Field | Value |
|-------|-------|
| Severity | Critical |
| Category | Integration / Configuration |
| Affected Components | BillingSystemNC, LogisticsSystemNC, OrderFulfillmentSystemNC, OrderFulfillmentSystemNCcanned |
| Discovery Method | SOQL Query |

**Description**: All four Named Credentials have `Endpoint = null`, meaning any Apex callout using `callout:{CredentialName}` will fail at runtime. Three production integration adapters (`DFOApexMockService`, `DeliveryTrackingService`, `LogisticsSystemAdapter`) depend on these credentials. This org cannot currently process billing, delivery tracking, or logistics fulfillment operations.

**Evidence**:
```json
{ "DeveloperName": "BillingSystemNC",       "Endpoint": null }
{ "DeveloperName": "LogisticsSystemNC",     "Endpoint": null }
{ "DeveloperName": "OrderFulfillmentSystemNC", "Endpoint": null }
{ "DeveloperName": "OrderFulfillmentSystemNCcanned", "Endpoint": null }
```

**Recommended Fix**: Configure endpoint URLs in Setup → Security → Named Credentials. For non-production environments, point to mock/stub services. Use an external credential with OAuth2 or Basic auth.

**Effort**: Medium (4–8 hours depending on mock service availability)

---

### SF-SEC-003: Hardcoded Tracking Reference in `LogisticsSystemAdapter`

| Field | Value |
|-------|-------|
| Severity | Critical |
| Category | Code Quality / Data Integrity |
| Affected Component | `LogisticsSystemAdapter.saveTrackingReference()` |
| Line | ~67 |
| Discovery Method | Static Analysis |

**Description**: A hardcoded tracking reference value `'TrackingRef:TRK-HUBSWQT18-4238'` is written to every Order Item regardless of the actual response from the Logistics system. This means all orders will appear to have the same (fake) tracking number.

**Evidence**:
```apex
public static void saveTrackingReference(String orderItemId){
    OrderItem oi = [select id, Description from OrderItem where id=:orderItemId];
    oi.Description = 'TrackingRef:TRK-HUBSWQT18-4238';  // HARDCODED — critical bug
    update oi;
}
```

**Recommended Fix**: Extract the tracking reference from the Logistics API response instead of hardcoding it.

**Effort**: Medium (requires Logistics API integration to be complete)

---

## 4. High Priority Findings

### SF-HIGH-001: Zero Test Coverage on CLM Controllers

| Field | Value |
|-------|-------|
| Severity | High |
| Category | Test Coverage |
| Affected Components | `CreateContractController`, `UpdateContractController` |
| Coverage | 0% (0/10 and 0/8 lines respectively) |

**Description**: Neither CLM controller has a test class. These controllers invoke `ConnectApi.Clm` methods which require specific test mocking. With 0% coverage, any deployment including these classes will fail in a production org (minimum 75% required for deployment).

**Recommended Fix**: Create `CreateContractControllerTest.cls` and `UpdateContractControllerTest.cls` using `Test.setMock()` or `ConnectApi` test utilities.

---

### SF-HIGH-002: Stale Integration User Credential (370+ Days No Login)

| Field | Value |
|-------|-------|
| Severity | High |
| Category | Security / Access |
| Affected User | Integration User (integration@00dak00000tnrxaeal.com) |
| Last Login | 2025-06-22 (370+ days ago) |
| Profile Permission | ViewAllData = true |

**Description**: The Integration User has `ViewAllData` permission and has not logged in for over a year. Stale credentials with broad data access represent a significant risk — if the credential is compromised and not actively monitored, unauthorized access could go undetected.

**Recommended Fix**: 
1. Verify if this integration is still in use
2. If yes: rotate the credentials and set up login monitoring
3. If no: deactivate the user immediately

---

### SF-HIGH-003: Low Coverage on Integration Adapters

| Field | Value |
|-------|-------|
| Severity | High |
| Category | Test Coverage |
| Affected Classes | DeliveryTrackingService (27%), LogisticsSystemAdapter (27%), DFOApexMockService (0%) |

**Description**: The `executeCallout()` method — the core business logic of all three integration adapters — is not tested. Tests only cover `getProviderAttributes()`. The `LogisticsSystemAdapter` returns a hardcoded 408 timeout response without attempting a real callout, and the `DFOApexMockService` always sets `isSuccess=true` then immediately sets error code 500 — a contradictory state.

**Recommended Fix**: Add test methods using `HttpCalloutMock` to test the callout, response parsing, and error handling paths.

---

### SF-HIGH-004: `DFOApexMockService` Misleading Success/Error State

| Field | Value |
|-------|-------|
| Severity | High |
| Category | Code Quality / Correctness |
| Affected Class | DFOApexMockService |

**Evidence**:
```apex
// Creates SUCCESS response, then immediately marks it as error
industriesintegrationfwk.IntegrationCalloutResponse integrationCalloutResponse = 
    new industriesintegrationfwk.IntegrationCalloutResponse(true);  // true = success
integrationCalloutResponse.setResponseCode(500);  // but sets 500 error!
integrationCalloutResponse.setErrorMessage('Internal Error - 500.');
```

**Description**: This creates a logically inconsistent state that will confuse downstream error handling.

---

## 5. Medium Priority Findings

### SF-MED-001: Dead/Commented-Out Code

| File | Lines | Description |
|------|-------|-------------|
| `LogisticsSystemAdapter.cls` | ~38 | `getResponseGroupAfterCallout` call commented out; method still exists |
| `DFOApexMockService.cls` | Multiple | Old interface implementation, old method signature, old response object commented out |

---

### SF-MED-002: OmniStudio Triggers at API v56

| Field | Value |
|-------|-------|
| Severity | Medium |
| Affected | VlocityScheduledJob, DRBulk, Interface_DRGenericTrigger, VlocityDataPack triggers |
| Current Version | 56 (Spring '22) |
| Target | 67 |

These are managed package triggers — upgrading OmniStudio to the latest release (already on Summer 2026 v262) should automatically update API versions.

---

### SF-MED-003: CLM Controllers at API v57

`CreateContractController` and `UpdateContractController` should be updated to API v67.0 to match the rest of the custom codebase and benefit from latest Apex features and security fixes.

---

## 6. Low Priority / Informational

| ID | Component | Finding | Recommendation |
|----|-----------|---------|----------------|
| SF-INFO-001 | Community Site Controllers | 0% coverage on Salesforce-generated site controllers | These are auto-generated; add basic smoke tests |
| SF-INFO-002 | ForecastService | Dynamic SOQL with `Database.query()` | Implementation is safe (bind variables used) but flag for PMD review |
| SF-INFO-003 | All 408 classes | `IsValid: false` | Likely a managed package metadata state; trigger recompilation if needed |

---

## 7. Apex Test Coverage

### 7.1 Org-Wide Custom Class Coverage

| Class | Lines Covered | Lines Uncovered | Coverage % | Status |
|-------|--------------|----------------|-----------|--------|
| ForecastService | 79 | 0 | 100% | ✅ |
| DeliveryTrackingService | 13 | 36 | 27% | ❌ |
| LogisticsSystemAdapter | 14 | 37 | 27% | ❌ |
| CreateContractController | 0 | 10 | 0% | ❌ |
| UpdateContractController | 0 | 8 | 0% | ❌ |
| MyProfilePageController | 0 | 24 | 0% | ⚠️ (generated) |
| SiteLoginController | 0 | 6 | 0% | ⚠️ (generated) |
| CommunitiesSelfRegController | 0 | 42 | 0% | ⚠️ (generated) |
| DFOApexMockService | 0 | 43 | 0% | ❌ |
| LightningSelfRegisterController | 0 | 77 | 0% | ⚠️ (generated) |

### 7.2 Test Classes Quality Assessment

| Test Class | Assessment |
|-----------|------------|
| ForecastServiceTest | ✅ Excellent — bulk test, edge cases, 8 test methods |
| LogisticsSystemAdapterTest | ⚠️ Good setup — but doesn't test executeCallout |
| DeliveryTrackingServiceTest | ⚠️ Only tests getProviderAttributes, not core logic |
| TestDataFactory | ✅ Well-structured factory |

---

## 8. Metadata Version Inventory

### Custom Code (Updatable)
| Type | Name | Current | Target | Priority |
|------|------|---------|--------|---------|
| ApexClass | CreateContractController | 57 | 67 | High |
| ApexClass | UpdateContractController | 57 | 67 | High |

### Managed Package (OmniStudio — v262 Summer 2026)
- 17 classes below v55 — maintained by Salesforce/OmniStudio, upgrade via package version
- 101 classes at v56, 248 at v66 — all within managed package

---

## 9. Deprecated Automation Inventory

| Type | Count | Notes |
|------|-------|-------|
| Active Workflow Rules | 0 | None found ✅ |
| Active Process Builders | 0 | None found ✅ |
| Custom Flows (Org-specific) | ~8 | MultiLevel_Quote_Approval, Add_QuoteLineItem_to_Quote_Custom, Create_Renewal_New, Custom_Assetize_Order_Flow, Order_To_Billing_Schedule, Schedule_Delivery_Flow, Update_Quote_Status, renewal |
| Active Approval Flows | 0 | None found via ProcessDefinition |

✅ No deprecated Process Builders or Workflow Rules — good org hygiene.

---

## 10. Scalability Risk Assessment

| Object | Records Found | Risk | Notes |
|--------|--------------|------|-------|
| Account | 1 (SFC Partners) | Low | Dev org |
| All others | Minimal | Low | Dev/demo org — not a data volume concern |

Integration architecture risk: 4 Named Credentials with null endpoints means no live integration calls can succeed. This is the primary scalability/reliability concern.

---

## 11. Connected App & Integration Review

### Named Credentials (All Unconfigured)
| Credential | Endpoint | Risk |
|-----------|---------|------|
| BillingSystemNC | null | 🔴 Critical — DFOApexMockService non-functional |
| LogisticsSystemNC | null | 🔴 Critical — DeliveryTrackingService + LogisticsSystemAdapter non-functional |
| OrderFulfillmentSystemNC | null | 🔴 Critical — DRO integration non-functional |
| OrderFulfillmentSystemNCcanned | null | 🟡 Medium — canned/mock credential unused |

### Integration Adapters
| Class | Named Credential | Status | Issue |
|-------|-----------------|--------|-------|
| DFOApexMockService | BillingSystemNC | 🔴 Broken | Null endpoint + contradictory success/error state |
| DeliveryTrackingService | LogisticsSystemNC | 🔴 Broken | Null endpoint |
| LogisticsSystemAdapter | LogisticsSystemNC | 🔴 Broken | Null endpoint + hardcoded tracking ref |

### User Access with ViewAllData
| User | Profile | Last Login | Risk |
|------|---------|------------|------|
| Integration User | Analytics Cloud Integration User | 2025-06-22 (370 days ago) | 🔴 High |
| revcloud pusuluri | System Administrator | 2026-06-24 (today) | ✅ Active |

---

## 12. Remediation Roadmap

| Priority | Finding | Effort | Target |
|----------|---------|--------|--------|
| 1 | Add `with sharing` to CreateContractController + UpdateContractController | 1h | Sprint 1 |
| 2 | Create test classes for both CLM controllers | 4h | Sprint 1 |
| 3 | Review/deactivate or rotate Integration User | 2h | Sprint 1 |
| 4 | Configure Named Credential endpoints | 4–8h | Sprint 1 |
| 5 | Fix DFOApexMockService contradictory success/error state | 1h | Sprint 1 |
| 6 | Fix hardcoded tracking reference in LogisticsSystemAdapter | 4h | Sprint 2 |
| 7 | Add executeCallout tests for all 3 integration adapters | 8h | Sprint 2 |
| 8 | Upgrade CreateContractController + UpdateContractController to API v67 | 0.5h | Sprint 2 |
| 9 | Remove commented-out dead code | 1h | Sprint 3 |

**Total estimated effort**: ~25–30 person-hours
