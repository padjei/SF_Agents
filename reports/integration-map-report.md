# Report Spec: Integration Map Report

> **Purpose**: Documents all integrations to and from the Salesforce org — APIs, callouts, Connected Apps, Named Credentials, and middleware.

## Output File

`reports/output/integration-map-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Integration Map

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Integration Overview

**Total Integrations Found**: {n}  
**Inbound**: {n} (external systems calling Salesforce)  
**Outbound**: {n} (Salesforce calling external systems)  
**Bidirectional**: {n}  

---

## Integration Diagram

```mermaid
graph LR
    subgraph Salesforce Org
        APEX[Apex Callouts]
        FLOW[Flow Actions]
        REST[REST API Exposure]
    end
    APEX -->|HTTPS/REST| SYS1[External System 1]
    APEX -->|SOAP| SYS2[Legacy ERP]
    SYS3[CRM Input] -->|Bulk API| REST
    SYS4[Event System] -->|Platform Events| FLOW
```

---

## 1. Outbound Integrations (Salesforce → External)

### INT-OUT-{NNN}: {Integration Name}

| Field | Value |
|-------|-------|
| Integration Name | |
| Named Credential | {credential name or "none"} |
| Endpoint | {base URL or description} |
| Protocol | REST / SOAP / GraphQL |
| Authentication | OAuth2 / Basic / Certificate / API Key |
| Calling Context | Apex Class / Flow / Trigger |
| Called From | {list of Apex classes that call it} |
| Trigger Condition | {When it fires — e.g., "On Opportunity Close Won"} |
| Data Sent | {Objects/fields transmitted} |
| Response Handling | {What happens with the response} |
| Error Handling | {Retry? Log? Exception?} |
| Frequency | {Real-time / Scheduled / Batch} |

---

## 2. Inbound Integrations (External → Salesforce)

### INT-IN-{NNN}: {Integration Name}

| Field | Value |
|-------|-------|
| Source System | |
| API Used | REST / SOAP / Bulk / Streaming / Platform Event |
| Objects Written | |
| Frequency | |
| Auth Method | OAuth2 Connected App / Session ID |
| Connected App | {app name} |
| Volume | {approx. records per run} |

---

## 3. Named Credentials Inventory

| Credential Name | Endpoint URL | Auth Type | Used By (Classes/Flows) | Certificate Expiry |
|----------------|-------------|---------|------------------------|-------------------|

---

## 4. Connected Apps (Inbound Auth)

| App Name | OAuth Scopes | Refresh Policy | Profiles/Users | Risk Level |
|----------|-------------|----------------|----------------|-----------|

---

## 5. Platform Events & Streaming

| Event Name | Direction | Producer | Consumer | Volume |
|-----------|-----------|---------|---------|--------|

---

## 6. External Services (Flow Integrations)

| Service Name | Swagger/OpenAPI | Operations Used | Invoked By |
|-------------|----------------|----------------|-----------|

---

## 7. Integration Risk Assessment

| Integration | Risk | Finding | Recommendation |
|------------|------|---------|---------------|
| | High | Refresh token valid until revoked | Set expiry policy |
| | Medium | No Named Credential — URL hardcoded in Apex | Migrate to Named Credential |
| | High | No error handling on callout | Add try/catch and retry logic |

---

## 8. Integration Recommendations

{Prioritized list of integration improvements}
```
