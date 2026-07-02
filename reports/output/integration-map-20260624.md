# Salesforce Integration Map

**Org**: sfdcdev — nextgencloudrevcloudllc-dev-ed.develop.my.salesforce.com  
**Date**: 2026-06-24  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Integration Overview

**Total Integrations Found**: 4 Named Credentials + 3 Apex Adapters  
**Inbound**: 0 confirmed (no exposed REST resources found in custom code)  
**Outbound**: 3 (Billing, Logistics Delivery Tracking, Logistics Order Fulfillment)  
**Status**: ⚠️ ALL outbound integrations non-functional — Named Credential endpoints are null  

---

## Integration Architecture Diagram

```mermaid
graph LR
    subgraph SF[Salesforce Revenue Cloud]
        IIF[Industries Integration\nFramework]
        DFO[DFOApexMockService\nglobal with sharing]
        DTS[DeliveryTrackingService\nglobal with sharing]
        LSA[LogisticsSystemAdapter\nglobal with sharing]
        NC1[BillingSystemNC\n⚠️ Null Endpoint]
        NC2[LogisticsSystemNC\n⚠️ Null Endpoint]
        NC3[OrderFulfillmentSystemNC\n⚠️ Null Endpoint]
        NC4[OrderFulfillmentSystemNCcanned\n⚠️ Null Endpoint]
        IIF --> DFO
        IIF --> DTS
        IIF --> LSA
        DFO --> NC1
        DTS --> NC2
        LSA --> NC2
        NC3 --> EXT3
        NC4 --> EXT4
    end

    NC1 -.->|❌ Unconfigured| EXT1[Billing System\nExternal]
    NC2 -.->|❌ Unconfigured| EXT2[Logistics System\nExternal]
    EXT3[Order Fulfillment System\nExternal]
    EXT4[Mock/Canned System\nExternal]
```

---

## 1. Outbound Integrations

### INT-OUT-001: Billing System Integration

| Field | Value |
|-------|-------|
| Integration Name | Billing System (DFO) |
| Named Credential | BillingSystemNC |
| Endpoint | **null (unconfigured)** |
| Protocol | REST/HTTPS |
| HTTP Method | POST |
| Path | `/delay/3` (mock) |
| Authentication | Named Credential (type unknown — not configured) |
| Implementing Class | DFOApexMockService |
| Interface | ProcessIntegrationProviderAdvanced |
| Trigger | Revenue Cloud billing events |
| Payload | JSON: `{message, requestGuid, inputRecordId, payload}` |
| Response Handling | Returns `IntegrationCalloutResponse` — **BUG**: success=true but code=500 |
| Timeout | 120,000 ms (2 minutes) |
| Status | ❌ Non-functional — null endpoint |

---

### INT-OUT-002: Logistics Delivery Tracking

| Field | Value |
|-------|-------|
| Integration Name | Logistics Delivery Tracking |
| Named Credential | LogisticsSystemNC |
| Endpoint | **null (unconfigured)** |
| Protocol | REST/HTTPS |
| HTTP Method | POST |
| Path | `/delay/3` (mock path) |
| Authentication | Named Credential |
| Implementing Class | DeliveryTrackingService |
| Interface | ProcessIntegrationProviderAdvanced |
| Trigger | Revenue Cloud delivery tracking requests |
| Payload | JSON: `{message: "Get Delivery Status from Logistics System", requestGuid, inputRecordId, payload}` |
| Response Handling | Returns code 202 (success) regardless of actual response |
| Timeout | 10,000 ms (10 seconds) |
| Provider Attributes | Named_Credential, TimeoutMs, Callback_URL |
| Status | ❌ Non-functional — null endpoint |

---

### INT-OUT-003: Logistics Order Fulfillment

| Field | Value |
|-------|-------|
| Integration Name | Logistics Order Placement |
| Named Credential | LogisticsSystemNC (shared with INT-OUT-002) |
| Endpoint | **null (unconfigured)** |
| Protocol | REST/HTTPS |
| HTTP Method | POST |
| Path | `/delay/3` (mock path) |
| Authentication | Named Credential |
| Implementing Class | LogisticsSystemAdapter |
| Interface | ProcessIntegrationProviderAdvanced |
| Trigger | Order schedule delivery |
| Payload | JSON: `{message: "Placed Order to Logistics", requestGuid, inputRecordId, payload}` |
| Response Handling | Always returns 408 Timeout (intentional simulation of timeout scenario) |
| Side Effect | Calls `saveTrackingReference()` → writes hardcoded 'TrackingRef:TRK-HUBSWQT18-4238' to OrderItem.Description |
| Timeout | 10,000 ms (10 seconds) |
| Provider Attributes | Named_Credential, TimeoutMs |
| Status | ❌ Non-functional — null endpoint + hardcoded tracking ref |

---

## 2. Named Credentials Inventory

| Credential API Name | Label | Endpoint | Auth Type | Principal Type | Used By |
|--------------------|----- |---------|-----------|----------------|---------|
| BillingSystemNC | Billing System NC | **null** | Unknown | null | DFOApexMockService |
| LogisticsSystemNC | LogisticsSystemNC | **null** | Unknown | null | DeliveryTrackingService, LogisticsSystemAdapter |
| OrderFulfillmentSystemNC | Order Fulfillment System NC | **null** | Unknown | null | DRO flows |
| OrderFulfillmentSystemNCcanned | OrderFulfillmentSystemNCcanned | **null** | Unknown | null | Canned/mock responses |

---

## 3. OmniStudio Integration Flows

### Revenue Cloud Managed Integrations (via OmniStudio Flows)

| Flow | External Service | Purpose |
|------|-----------------|---------|
| callRtSvc | Rating Service | Product pricing/rating calculation |
| EntlRfsh | Entitlement Service | Usage entitlement refresh |
| OrchUseMgmt | Usage Management | Consumption orchestration |
| Schdlr / Orch | Recurrence Scheduler | Subscription scheduling |
| RecordTaxTrans / RecordTaxReversal | Tax Service | Tax calculation and reversal |
| ExptAndSyncRecWPtnr | Partner Connect | Partner record synchronization |

---

## 4. Integration Risk Assessment

| Integration | Risk Level | Finding | Recommendation |
|------------|-----------|---------|---------------|
| BillingSystemNC | 🔴 Critical | Null endpoint — non-functional | Configure endpoint URL before production |
| LogisticsSystemNC | 🔴 Critical | Null endpoint — non-functional | Configure endpoint URL before production |
| OrderFulfillmentSystemNC | 🔴 Critical | Null endpoint — non-functional | Configure endpoint URL before production |
| DFOApexMockService | 🔴 Critical | success=true + code=500 (contradictory) | Fix to return success=false with code=500 |
| LogisticsSystemAdapter | 🔴 Critical | Hardcoded tracking reference | Parse tracking ref from API response |
| LogisticsSystemAdapter | 🟡 Medium | Always returns 408 (simulated timeout) | Replace with real response handling |
| DeliveryTrackingService | 🟡 Medium | Returns 202 regardless of actual HTTP status | Validate actual response status code |
| Integration User | 🔴 High | 370+ days since last login with ViewAllData | Rotate credentials, implement monitoring |

---

## 5. Integration Recommendations

1. **Immediate**: Configure all 4 Named Credential endpoints before any production deployment
2. **Sprint 1**: Fix `DFOApexMockService` contradictory response state
3. **Sprint 1**: Replace hardcoded tracking reference with API response value in `LogisticsSystemAdapter`
4. **Sprint 2**: Implement proper HTTP status code validation in `DeliveryTrackingService`
5. **Sprint 2**: Replace `LogisticsSystemAdapter` hardcoded 408 timeout with real callout logic
6. **Sprint 2**: Add retry logic for transient failures in all three adapters
7. **Sprint 3**: Add monitoring/alerting for integration failures (Platform Events or custom logging)
