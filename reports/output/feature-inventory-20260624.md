# Salesforce Feature Inventory

**Org**: sfdcdev — nextgencloudrevcloudllc-dev-ed.develop.my.salesforce.com  
**Date**: 2026-06-24  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Summary Counts

| Category | Count | Notes |
|----------|-------|-------|
| Apex Classes | 408 | 10 custom/org-level; 398 OmniStudio managed |
| Apex Triggers | 4 | All OmniStudio managed (v56) |
| Lightning Web Components | TBD | Managed package |
| Active Flows | 100+ | Mix of managed & 8 org-specific |
| Active Approval Processes | 0 | None active |
| Active Workflow Rules | 0 | None |
| Active Process Builders | 0 | None |
| Installed Packages | 1 | OmniStudio v262 Summer 2026 |
| Named Credentials | 4 | All with null endpoints |
| Active Users | 21 | 1 admin, 1 integration, community/guest users |

---

## 1. Installed Packages

| Package Name | Publisher | Namespace | Version | Season |
|-------------|-----------|-----------|---------|--------|
| OmniStudio | Salesforce | omnistudio | 262 | Summer 2026 |

---

## 2. Custom Org-Level Apex Classes

### Revenue Cloud / CLM Domain
| Class | API Version | Purpose | Coverage | Issues |
|-------|-------------|---------|----------|--------|
| CreateContractController | 57 | LWC controller — creates CLM contract via ConnectApi | 0% | No sharing, no tests |
| UpdateContractController | 57 | LWC controller — updates CLM contract via ConnectApi | 0% | No sharing, no tests |

### Order Fulfillment & Integration Domain
| Class | API Version | Purpose | Coverage | Issues |
|-------|-------------|---------|----------|--------|
| DFOApexMockService | 61 | Billing system integration adapter (ProcessIntegrationProviderAdvanced) | 0% | Null endpoint, contradictory response state |
| DeliveryTrackingService | 61 | Logistics delivery tracking adapter | 27% | Null endpoint, executeCallout untested |
| LogisticsSystemAdapter | 61 | Order-to-logistics fulfillment adapter | 27% | Null endpoint, hardcoded tracking ref |

### Sales Analytics Domain
| Class | API Version | Purpose | Coverage | Issues |
|-------|-------------|---------|---------|--------|
| ForecastService | 61 | Multi-filter sales forecast with weighted pipeline | 100% | Dynamic SOQL (safe) |

### Test Infrastructure
| Class | API Version | Purpose |
|-------|-------------|---------|
| TestDataFactory | 66 | Shared test data builder — Account, Contact, Opp, Contract, Order, OrderItem, Product, User |
| ForecastServiceTest | 66 | 8 test methods including bulk test |
| DeliveryTrackingServiceTest | 66 | Tests getProviderAttributes only |
| LogisticsSystemAdapterTest | 66 | Tests saveTrackingReference + getProviderAttributes |

---

## 3. Active Flows Inventory

### Org-Specific Custom Flows
| Flow Name | Process Type | Version | Purpose |
|-----------|-------------|---------|---------|
| MultiLevel_Quote_Apporval | ApprovalWorkflow | 1 | Multi-level quote approval process |
| Add_QuoteLineItem_to_Quote_Custom | AutoLaunchedFlow | 2 | Customized QLI → Quote addition |
| Create_Renewal_New | AutoLaunchedFlow | 1 | New renewal order creation |
| Custom_Assetize_Order_Flow | AutoLaunchedFlow | 1 | Custom order-to-asset conversion |
| Order_To_Billing_Schedule | AutoLaunchedFlow | 1 | Order to billing schedule linkage |
| Schedule_Delivery_Flow | AutoLaunchedFlow | 1 | Delivery scheduling logic |
| Update_Quote_Status | AutoLaunchedFlow | 1 | Quote status state management |
| renewal | AutoLaunchedFlow | 1 | Asset renewal flow |

### Managed Package Flows by Domain

| Domain | Count | Key Flows |
|--------|-------|-----------|
| Appointments (Field Service) | 15 | Inbound/outbound scheduling, guest appointments, payment |
| AutoLaunchedFlow (Revenue) | 60+ | Assetize Order, ARC (Amend/Renew/Cancel), O2BS, Rating, Billing, Collections |
| ApprovalWorkflow | 3 | MultiLevel Quote Approval, Process Simple Approval, Request Flow Activation |
| DataCapture | 3 | Field Service Mobile data capture flows |
| EvaluationFlow | 1 | CMS approval step evaluation |
| FieldServiceMobile | 1 | Lead and opportunity creation |

**Selected Revenue Cloud Flows:**

| Flow | Purpose |
|------|---------|
| arcFlow | Amend, Renew, and Cancel Assets |
| o2aFlow | Assetize Order (Order → Asset) |
| o2bsflows | Order to Billing Schedule |
| Auto_Renew | Automatically Renew Expiring Assets |
| RenewalOpp | Create and Update Renewal Opportunities |
| callRtSvc | Call Rating Service |
| EntlRfsh | Call Entitlement Refresh Service |
| OrchUseMgmt | Orchestrate Usage Management |
| BackPropagateFoliToOI | Back-propagate fulfillment attributes |

---

## 4. Integration Features

### Named Credentials (All Unconfigured)
| Credential | Intended System | Used By |
|-----------|----------------|---------|
| BillingSystemNC | Billing/DFO System | DFOApexMockService |
| LogisticsSystemNC | Logistics Provider | DeliveryTrackingService, LogisticsSystemAdapter |
| OrderFulfillmentSystemNC | Order Fulfillment System | Delivery/Order flows |
| OrderFulfillmentSystemNCcanned | Mock/Canned Responses | Testing |

### industriesintegrationfwk Integration Pattern
All 3 custom integration adapters implement `ProcessIntegrationProviderAdvanced` from the `industriesintegrationfwk` package — the Salesforce Industries Integration Framework pattern.

---

## 5. OmniStudio Features

| Category | Examples |
|----------|---------|
| Triggers | VlocityScheduledJob, DRBulk, Interface_DRGenericTrigger, VlocityDataPack |
| Key Utilities | OmniScriptCompilerCtrl, FlexCardController, IntegrationProcedureService |
| Batch Jobs | DRProcessBatch, DRReprocessBatch, DRCleanupBatch, VlocityBatchFramework |
| Key Services | ApplicationService, BusinessProcessController, DocumentTemplateService |

---

## 6. User & Access Features

| User Type | Count | Access Level |
|-----------|-------|-------------|
| System Administrator | 1 | Full (Modify + View All Data) |
| Integration User | 1 | ViewAllData |
| Community/Portal Users | 14 | Limited (community profiles) |
| Automated Process Users | 2 | System |
| Guest Users | Multiple | Minimal profile access |
