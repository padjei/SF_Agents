# Business Requirements Document

**System**: nextgencloudrevcloudllc — Salesforce Revenue Cloud Implementation  
**Prepared By**: Claude Reverse Engineering Agent  
**Date**: 2026-06-24  
**Version**: 1.0 (Reverse Engineered)  
**Status**: Draft — Requires Business Validation  

---

> **Disclaimer**: This document was reverse-engineered from Salesforce org metadata. It represents what was built, not necessarily the original design intent. All requirements should be validated with business stakeholders.

---

## Table of Contents
1. Executive Overview
2. Business Context
3. Feature Inventory by Domain
4. Functional Requirements
5. Business Rules
6. User Roles & Access
7. Automation Requirements
8. Integration Requirements
9. Non-Functional Requirements

---

## 1. Executive Overview

The system implements a full **Revenue Lifecycle Management (RLM)** platform on Salesforce, supporting the end-to-end commercial process from opportunity management through quoting, contract lifecycle, order management, order fulfillment, asset lifecycle, billing schedule generation, and renewal automation. The platform serves sales, operations, finance, and partner/customer-facing portal users.

**Platform**: Salesforce Revenue Cloud on OmniStudio (API v67.0)  
**Business Domains**: Sales, Revenue Operations, Contract Management, Order Fulfillment, Billing, Asset Management, Renewal Management  
**Implementation Complexity**: Enterprise  
**User Segments**: Internal Sales Reps, Operations, Admins; External Partners, Community Users  

---

## 2. Business Context

**Industry**: Technology / SaaS (inferred from product, subscription asset, and renewal patterns)  
**Business Model**: Recurring subscription and usage-based revenue  
**Key Business Processes**:
- Quote-to-Cash (Q2C)
- Contract Lifecycle Management (CLM)
- Order-to-Fulfillment
- Subscription Asset Management
- Renewal Management
- Usage Metering & Billing
- Collections Management
- Partner Portal

---

## 3. Feature Inventory by Domain

### 3.1 Sales Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Sales Pipeline Management | Opportunity object | Track deals through sales stages with weighted forecasting |
| Sales Forecasting | ForecastService | Multi-filter weighted pipeline forecast with best case / commit / closed won analysis |
| Lead Management | Sales Flows (CreateSalesLead, CreateSalesContact) | Convert leads to contacts and opportunities |
| Quote Generation | Quoting AI Flows | Create initial, amendment, and renewal quotes on opportunities |
| Multi-Level Approval | MultiLevel_Quote_Apporval Flow | Approval routing for quotes with discount thresholds |

### 3.2 Contract Lifecycle Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Contract Creation | CreateContractController + ConnectApi.Clm | Create CLM contracts from source records with optional document generation |
| Contract Amendment | UpdateContractController + ConnectApi.Clm | Amend existing contracts |
| Contract Approval | Approval Workflow Flows | Route contracts for approval |

### 3.3 Order Management Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Order Activation | Order object + Order Flows | Convert approved quotes to orders |
| Order Line Management | OrderItem object | Line-level product and pricing management |
| Order Fulfillment | LogisticsSystemAdapter + Schedule_Delivery_Flow | Submit orders to logistics system, track delivery |
| Order-to-Asset | Custom_Assetize_Order_Flow | Convert delivered orders to billable assets |
| Delivery Tracking | DeliveryTrackingService | Real-time delivery status from logistics system |

### 3.4 Billing Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Billing Schedule Generation | Order_To_Billing_Schedule Flow + o2bsflows | Generate billing schedules from orders |
| Invoice Management | Billing Agent Flows (GetInvoiceDocumentPDF) | Retrieve invoice PDFs |
| Payment Management | Billing Agent Flows (GetUnpaidInvoice, GetPaymentPlanDetails) | Manage payment plans |
| Tax Recording | Create Tax Transaction Flow | Record tax on billing transactions |
| Tax Reversals | Record Tax Reversals Flow | Process tax reversal on cancellations |
| Collections | Collections Flows | Create collection plans, send payment reminders, update payment details |

### 3.5 Asset Lifecycle Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Asset Renewal | Auto_Renew + renewal + Create_Renewal_New Flows | Automatically detect and process expiring assets |
| Asset Amendment | ARC Flow | Amend existing active assets |
| Asset Cancellation | ARC Flow | Cancel active assets |
| Usage Tracking | Usage Management Flows | Track consumption against entitlements |
| Entitlement Refresh | EntlRfsh Flow | Refresh usage entitlements on schedule |

### 3.6 Partner & Community Domain
| Feature | Components | Description |
|---------|-----------|-------------|
| Partner Portal | SFCPartnerCommunity Profile + Experience | Partner community for deal management |
| Customer Community Plus | SFCCustomerCommunityPlus Profiles | Customer self-service portal |
| Appointment Booking | Appointment Management Flows (16) | Full appointment lifecycle for field service |
| DocuSign Integration | DocuSign classes + DefaultDocuSignOmniScriptIntegration | eSignature for contracts |

---

## 4. Functional Requirements

### FR-001: Create CLM Contract from Source Record
**Domain**: Contract Lifecycle  
**Source**: CreateContractController.cls  
**Description**: The system must allow users to create a new CLM contract from any supported source record (Opportunity, Quote, Order) with optional automatic document generation.  
**Acceptance Criteria**:
- Given a valid source record ID and an auto-docgen flag, a new Contract record is created
- The system returns the new Contract ID and Contract Name
- Auto document generation is triggered when autoDocgen = true

### FR-002: Update Existing CLM Contract
**Domain**: Contract Lifecycle  
**Source**: UpdateContractController.cls  
**Description**: The system must allow users to amend an existing CLM contract, triggering document regeneration as needed.  
**Acceptance Criteria**:
- Given a valid source contract ID, the CLM contract is updated
- The updated Contract ID is returned to the caller

### FR-003: Weighted Sales Forecast
**Domain**: Sales Analytics  
**Source**: ForecastService.cls  
**Description**: Sales managers and reps must be able to view a rolling multi-month weighted pipeline forecast, filterable by owner and opportunity stage.  
**Acceptance Criteria**:
- Horizon configurable from 1 to 24 months (defaults to 6)
- Shows weighted amount, best case, commit, and closed won per month
- Overall pipeline coverage ratio and win rate trend displayed
- Filterable by opportunity owner and stage
- Handles 200+ opportunities in a single transaction

### FR-004: Submit Order to Logistics System
**Domain**: Order Fulfillment  
**Source**: LogisticsSystemAdapter.cls, Schedule_Delivery_Flow  
**Description**: The system must automatically submit activated orders to the logistics system and track fulfillment status.  
**Acceptance Criteria**:
- Upon order activation, logistics adapter receives order details
- A tracking reference is stored on the order item
- Timeout and error responses are handled gracefully

### FR-005: Track Delivery Status
**Domain**: Order Fulfillment  
**Source**: DeliveryTrackingService.cls  
**Description**: The system must retrieve real-time delivery status from the logistics system.  
**Acceptance Criteria**:
- Delivery status can be queried by requestGuid and inputRecordId
- Response code 202 indicates successful status retrieval
- Named Credential used for secure endpoint management

### FR-006: Billing System Integration
**Domain**: Billing  
**Source**: DFOApexMockService.cls  
**Description**: The system must integrate with the external billing system to synchronize billing events.  
**Acceptance Criteria**:
- Billing events are transmitted via POST to BillingSystemNC endpoint
- Integration response is processed and status returned to Revenue Cloud

### FR-007: Automatic Asset Renewal
**Domain**: Asset Lifecycle  
**Source**: Auto_Renew, renewal, Create_Renewal_New Flows  
**Description**: The system must automatically identify expiring assets and initiate renewal opportunities.  
**Acceptance Criteria**:
- Expiring assets are detected based on subscription end dates
- A renewal opportunity is automatically created
- Renewal quote is generated on the new opportunity

---

## 5. Business Rules

### BR-001: Contract Requires Source Record
**Source**: CreateContractController — parameter validation  
**Rule**: A CLM contract can only be created when a valid source record ID is provided  
**Enforcement**: Application-level (currently lacks explicit validation — finding)

### BR-002: Quote Multi-Level Approval Required
**Source**: MultiLevel_Quote_Apporval Flow  
**Rule**: Quotes must go through multi-level approval before order creation  
**Enforcement**: Approval Workflow Flow (active)

### BR-003: Forecast Horizon Bounded to 1–24 Months
**Source**: ForecastService.getForecast() — validation logic  
**Rule**: Forecast horizon must be between 1 and 24 months; values outside this range default to 6  
**Enforcement**: Code validation (`if (horizon == null || horizon <= 0 || horizon > 24) ? 6 : horizon`)

### BR-004: Order Items Carry Tracking References
**Source**: LogisticsSystemAdapter.saveTrackingReference()  
**Rule**: Each Order Item fulfillment must record a logistics tracking reference in the Description field  
**Enforcement**: Code — currently hardcoded (defect)

---

## 6. User Roles & Access

| Role | Profile | Key Capabilities | Data Scope |
|------|---------|-----------------|-----------|
| System Administrator | System Administrator | All operations, all records | Modify All + View All |
| Integration Service | Analytics Cloud Integration User | API data access for analytics | View All Data |
| CLM Admin | StandardUserExtended | Contract lifecycle management | Standard sharing |
| CLM Runtime | StandardUserExtended | Execute CLM operations | Standard sharing |
| DocuSign Integration | StandardUserExtended | eSignature document processing | Standard sharing |
| Partner Rep | Custom Partner Community User | Partner deal management | Partner community |
| Customer | SFCCustomerCommunityPlus | Self-service portal | Community sharing |

---

## 7. Automation Requirements

| Process | Trigger | Automation Type | Business Purpose |
|---------|---------|----------------|-----------------|
| Quote line item addition | Quote updated | Flow (AutoLaunched) | Add products to quotes |
| Quote status update | Approval decision | Flow (AutoLaunched) | Reflect approval outcome |
| Order assetization | Order fulfilled | Flow (AutoLaunched) | Create billable assets |
| Billing schedule | Order activated | Flow (AutoLaunched) | Generate billing timeline |
| Delivery scheduling | Order confirmed | Flow (AutoLaunched) | Schedule fulfillment |
| Asset renewal | Asset expiry approaching | Flow (AutoLaunched) | Auto-renew subscriptions |
| Multi-level approval | Quote submitted | Approval Flow | Route to approvers |

---

## 8. Integration Requirements

| Integration | External System | Direction | Protocol | Auth |
|------------|----------------|-----------|----------|------|
| Billing Events | Billing System (BillingSystemNC) | Outbound | REST/HTTPS | Named Credential |
| Delivery Tracking | Logistics System (LogisticsSystemNC) | Bidirectional | REST/HTTPS | Named Credential |
| Order Fulfillment | Logistics System (LogisticsSystemNC) | Outbound | REST/HTTPS | Named Credential |
| Order Fulfillment Alt | Order Fulfillment System (OrderFulfillmentSystemNC) | Outbound | REST/HTTPS | Named Credential |
| eSignature | DocuSign | Outbound | REST | OAuth/Named Credential |

**⚠️ All Named Credentials currently have null endpoints — integrations are non-functional.**

---

## 9. Non-Functional Requirements

| Requirement | Target | Current State |
|-------------|--------|--------------|
| Apex Test Coverage | ≥85% custom code | ~30% (weighted avg custom classes) |
| Integration Timeout | 10–120 seconds | Configured per adapter |
| Forecast Performance | <10 seconds for 200+ records | ✅ Met (bulk test passes) |
| Security | `with sharing` on all @AuraEnabled | ❌ 2 controllers missing |
| API Version | ≥ 55.0 | ❌ 2 classes at v57 (should be 67) |
| Data Access | Principle of least privilege | ⚠️ Integration User has ViewAllData |
