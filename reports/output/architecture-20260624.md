# Salesforce Architecture Document

**Org**: sfdcdev — nextgencloudrevcloudllc-dev-ed.develop.my.salesforce.com  
**Date**: 2026-06-24  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Table of Contents
1. System Overview
2. Platform Stack
3. Custom Code Architecture
4. Integration Architecture
5. Automation Architecture
6. Data Architecture
7. Security Architecture
8. Technical Debt Summary

---

## 1. System Overview

This org implements **Salesforce Revenue Cloud (Revenue Lifecycle Management)** — a full Quote-to-Cash platform built on OmniStudio. The platform orchestrates the complete commercial lifecycle from product catalog management, CPQ (Configure-Price-Quote), contract lifecycle management, order management, billing, and usage-based entitlements.

The custom code layer is thin and focused on:
1. CLM (Contract Lifecycle Management) integration via `ConnectApi.Clm`
2. External fulfillment system integration (Logistics + Billing + Order Fulfillment)
3. Sales forecasting analytics

```
┌─────────────────────────────────────────────────────────┐
│              Salesforce Platform (API v67.0)             │
├──────────────────────┬──────────────────────────────────┤
│  OmniStudio v262     │  Revenue Cloud (RLM)             │
│  (Managed Package)   │  (Managed Package)               │
│  · 398 Apex Classes  │  · Revenue Flows (ARC, O2A, O2BS)│
│  · 4 Triggers        │  · Billing Flows                 │
│  · 100+ Flows        │  · Quoting AI Flows              │
│  · FlexCards         │  · Collections Flows             │
│  · OmniScripts       │  · Usage Management              │
├──────────────────────┴──────────────────────────────────┤
│           Custom Org Layer (10 Apex Classes)             │
│  · CLM Controllers (CreateContract, UpdateContract)      │
│  · Integration Adapters (Billing, Logistics, DFO)       │
│  · ForecastService                                       │
│  · TestDataFactory                                       │
├─────────────────────────────────────────────────────────┤
│                  External Systems                        │
│  · Billing System (BillingSystemNC — unconfigured)       │
│  · Logistics System (LogisticsSystemNC — unconfigured)   │
│  · Order Fulfillment (OrderFulfillmentSystemNC — unconf) │
└─────────────────────────────────────────────────────────┘
```

---

## 2. Platform Stack

| Layer | Technology | Version |
|-------|-----------|---------|
| CRM Platform | Salesforce | API v67.0 |
| Automation Engine | OmniStudio | v262 (Summer 2026) |
| Revenue Management | Revenue Lifecycle Management | v67 |
| Contract Lifecycle | CLM (ConnectApi.Clm) | v57–67 |
| Integration Framework | industriesintegrationfwk | Current |
| Field Service | Salesforce Field Service | Current |
| Communities | Experience Cloud | Current |
| Appointment Management | Appointment Management | Current |

---

## 3. Custom Code Architecture

### 3.1 CLM Controller Layer

```
LWC Component (UI)
       │
       ▼ @AuraEnabled
CreateContractController.cls  ──→  ConnectApi.Clm.createContract()
UpdateContractController.cls  ──→  ConnectApi.Clm.updateContract()
       │
       ▼
ConnectApi → CLM Engine → Contract SObject
```

**Issues**: Both controllers run in implicit system context (no `with sharing`), have 0% test coverage, and are at API v57.

### 3.2 Integration Adapter Layer (Industries Integration Framework)

All three adapters implement `industriesintegrationfwk.ProcessIntegrationProviderAdvanced`:

```
Revenue Cloud Flow / Process
          │
          ▼ executeCallout(requestGuid, inputRecordId, payload, attributes, httpProvider)
┌─────────────────────────────────────────────────────────┐
│  DFOApexMockService     → callout:BillingSystemNC        │
│  DeliveryTrackingService → callout:LogisticsSystemNC     │
│  LogisticsSystemAdapter  → callout:LogisticsSystemNC     │
└─────────────────────────────────────────────────────────┘
          │
          ▼ (Named Credentials — all null endpoints)
    ⚠️ External Systems (NOT REACHABLE — endpoints unconfigured)
```

**Provider Attributes Pattern**: Each adapter exposes configuration via `getProviderAttributes()` — Named Credential, Timeout, Callback URL. This allows admin configuration without code changes.

### 3.3 Forecast Service

```
LWC Component (ForecastService consumers)
       │
       ▼ @AuraEnabled(cacheable=true)
ForecastService.getFilterOptions()  → User + OpportunityStage SOQL
ForecastService.getForecast(ownerId, stageName, horizon)
       │
       ├─ Dynamic month bucket generation (horizon: 1–24 months)
       ├─ Probability weighting by stage
       ├─ Weighted / BestCase / Commit / ClosedWon calculations
       └─ Returns ForecastResponse { rows[], totalForecast, pipelineCoverage, winRateTrend }
```

### 3.4 Test Infrastructure

```
TestDataFactory (shared builder)
├── createAccount()
├── createContact()
├── createOpportunity() / createOpportunities() (bulk)
├── createContract()
├── createOrder() → createOrderItem()
├── createProduct() → createPricebookEntry()
└── createStandardUser()
```

---

## 4. Integration Architecture

### 4.1 Integration Map

```mermaid
graph LR
    subgraph SF[Salesforce Revenue Cloud]
        BILLING[DFOApexMockService]
        DELIVERY[DeliveryTrackingService]
        LOGISTICS[LogisticsSystemAdapter]
        NC1[BillingSystemNC]
        NC2[LogisticsSystemNC]
        NC3[OrderFulfillmentSystemNC]
    end

    BILLING -.->|callout - NULL ENDPOINT| NC1 -.->|❌ Unconfigured| EXT1[Billing System]
    DELIVERY -.->|callout - NULL ENDPOINT| NC2 -.->|❌ Unconfigured| EXT2[Logistics System]
    LOGISTICS -.->|callout - NULL ENDPOINT| NC2
    NC3 -.->|❌ Unconfigured| EXT3[Order Fulfillment System]
```

### 4.2 Integration Pattern Details

| Adapter | Interface | Named Credential | Direction | Response |
|---------|-----------|-----------------|-----------|---------|
| DFOApexMockService | ProcessIntegrationProviderAdvanced | BillingSystemNC | Outbound | Always success=true, code=500 (bug) |
| DeliveryTrackingService | ProcessIntegrationProviderAdvanced | LogisticsSystemNC | Outbound | POST /delay/3, returns 202 |
| LogisticsSystemAdapter | ProcessIntegrationProviderAdvanced | LogisticsSystemNC | Outbound | POST /delay/3, always returns 408 (intentional timeout simulation) |

---

## 5. Automation Architecture

### 5.1 Revenue Lifecycle Automation Chain

```
Opportunity (Closed Won)
    │
    ▼ [Quoting AI Flows]
Quote Creation / Amendment / Renewal
    │ createInitialQuoteOnOpp / createAmendmentQuote / createRenewalQuote
    ▼
Quote Line Items
    │ Add_QuoteLineItem_to_Quote_Custom (org flow)
    │ queryQuoteLineRecords / updateQuoteDetails / updateQuoteLineItemDetails
    ▼
[Approval] MultiLevel_Quote_Apporval
    │
    ▼ Update_Quote_Status (org flow)
Order Creation
    │
    ▼ Custom_Assetize_Order_Flow (org flow) → o2aFlow (managed)
Assets Created
    │
    ▼ Order_To_Billing_Schedule (org flow) → o2bsflows (managed)
Billing Schedules
    │
    ▼ Schedule_Delivery_Flow (org flow)
Delivery Triggered
    │
    ▼ LogisticsSystemAdapter.executeCallout()
        └─ saveTrackingReference() → OrderItem.Description = 'TrackingRef:...'
```

### 5.2 Renewal Automation

```
Expiring Assets → Auto_Renew (managed) → renewal (org flow) → Create_Renewal_New (org flow) → RenewalOpp (managed) → New Opportunity
```

---

## 6. Data Architecture

### Standard Objects in Use (Revenue Cloud Context)

| Object | Role in Revenue Cloud |
|--------|----------------------|
| Account | Customer account — parent of all commercial transactions |
| Opportunity | Sales pipeline — triggers quote creation |
| Quote | CPQ output — drives pricing and approval |
| Order | Commercial commitment — drives fulfillment + billing |
| OrderItem | Line item — links to PricebookEntry, carries tracking reference |
| Contract | CLM document — created/updated via CreateContractController |
| Asset | Post-order asset — created by Assetize Order flow |
| Product2 | Product catalog — consumed by Revenue Cloud |
| PricebookEntry | Pricing — links product to pricebook |

---

## 7. Security Architecture

### 7.1 User Access Levels

| Profile | Data Access | Users |
|---------|------------|-------|
| System Administrator | Modify All + View All | 1 (psraonew.pricing@gmail.com) |
| Analytics Cloud Integration User | View All Data | 1 (Integration User — stale) |
| StandardUserExtended | Standard | 3 (CLM Runtime, CLM Admin, DocuSign) |
| Community Profiles | Object-level only | 8 community/partner users |
| Guest Profiles | Minimal | 5 guest site users |

### 7.2 Sharing Model (inferred)

| Finding | Detail |
|---------|--------|
| OWD | Not queried — default assumed Salesforce standard |
| CreateContractController | Runs in system context (missing `with sharing`) |
| ForecastService | Correctly uses `public with sharing` |
| Integration Adapters | Correctly use `global with sharing` |

---

## 8. Technical Debt Summary

| Category | Severity | Count | Notes |
|----------|----------|-------|-------|
| Missing `with sharing` | Critical | 2 classes | CLM controllers |
| 0% test coverage | High | 3 custom classes | CreateContract, UpdateContract, DFOApexMockService |
| <30% coverage | High | 2 classes | DeliveryTracking, LogisticsAdapter |
| Null Named Credential endpoints | Critical | 4 credentials | Integrations non-functional |
| Hardcoded data | Critical | 1 line | Tracking reference in LogisticsSystemAdapter |
| Dead code | Medium | 2 files | Commented-out code blocks |
| Old API versions | Medium | 2 classes | CLM controllers at v57 |
| Stale user credential | High | 1 user | Integration User 370+ days |
