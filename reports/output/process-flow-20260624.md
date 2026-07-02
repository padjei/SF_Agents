# Business Process Flow Document

**Org**: sfdcdev — nextgencloudrevcloudllc-dev-ed.develop.my.salesforce.com  
**Date**: 2026-06-24  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## 1. Process Inventory Summary

| Process | Type | Trigger | Status | Domain |
|---------|------|---------|--------|--------|
| MultiLevel Quote Approval | ApprovalWorkflow | Manual submit | Active | Sales/Revenue |
| Add QuoteLineItem to Quote Custom | AutoLaunchedFlow | Invocable | Active | Revenue |
| Create Renewal New | AutoLaunchedFlow | Invocable | Active | Asset Lifecycle |
| Custom Assetize Order Flow | AutoLaunchedFlow | Invocable | Active | Order Management |
| Order To Billing Schedule | AutoLaunchedFlow | Invocable | Active | Billing |
| Schedule Delivery Flow | AutoLaunchedFlow | Invocable | Active | Fulfillment |
| Update Quote Status | AutoLaunchedFlow | Invocable | Active | Sales |
| renewal | AutoLaunchedFlow | Invocable | Active | Asset Lifecycle |
| LogisticsSystemAdapter | Apex | Invocable | Active | Fulfillment |
| DeliveryTrackingService | Apex | Invocable | Active | Fulfillment |
| DFOApexMockService | Apex | Invocable | Active | Billing |

---

## 2. End-to-End Quote-to-Cash Process

```mermaid
flowchart TD
    OPP([Opportunity Closed Won]) --> QUOTE[Create Initial Quote\ncreateinitialQuoteOnOpp]
    QUOTE --> QLI[Add Quote Line Items\nAdd_QuoteLineItem_to_Quote_Custom]
    QLI --> PRICING[Apply Discounts\napplyDiscountToQuoteLine]
    PRICING --> APPROVAL{Multi-Level\nApproval}
    APPROVAL -->|Approved| UPDSTATUS[Update Quote Status\nUpdate_Quote_Status]
    APPROVAL -->|Rejected| REVISE[Revise Quote]
    REVISE --> PRICING
    UPDSTATUS --> ORDER[Create Order]
    ORDER --> ASSET[Assetize Order\nCustom_Assetize_Order_Flow]
    ORDER --> BILLING[Create Billing Schedule\nOrder_To_Billing_Schedule]
    ORDER --> DELIVERY[Schedule Delivery\nSchedule_Delivery_Flow]
    DELIVERY --> LOGISTICS[LogisticsSystemAdapter\nexecuteCallout]
    LOGISTICS -->|TrackingRef| ORDERITEM[OrderItem.Description\n= TrackingRef:TRK-...]
    ASSET --> ENTITLEMENT[Create Entitlements\nUsage Management]
    BILLING --> INVOICE[Generate Invoices\nBilling Flows]
    ENTITLEMENT --> RENEWAL{Asset\nExpiring?}
    RENEWAL -->|Yes| AUTORENEW[Auto Renew\nCreate_Renewal_New]
    AUTORENEW --> OPP
```

---

## 3. Quote Management Processes

### FLOW-001: Add QuoteLineItem to Quote Custom
**Purpose**: Add products to a quote in the quoting process  
**Type**: AutoLaunchedFlow (Invocable)  
**Version**: 2 (customized from standard)

**Process Steps**:
1. Receive Quote ID and line item parameters as input variables
2. Create QuoteLineItem record linked to the Quote
3. Apply standard product configurations and attributes
4. Return result to calling process or UI component

**Note**: Version 2 indicates this was customized from the standard Salesforce `addQuoteLineItemToQuote` flow.

---

### FLOW-002: Update Quote Status
**Purpose**: Synchronize quote status after approval decisions  
**Type**: AutoLaunchedFlow (Invocable)

**Process Steps**:
1. Triggered after approval workflow completes
2. Get current Quote record
3. Update Status field based on approval outcome
4. If approved: set to "Approved" → enable order creation
5. If rejected: set to "Needs Review" → notify owner

---

### FLOW-003: Multi-Level Quote Approval
**Purpose**: Route quotes through tiered approval based on discount levels  
**Type**: ApprovalWorkflow (Invocable)

**Process Steps**:
1. Rep submits quote for approval
2. System evaluates approval criteria
3. Route to first-level approver (e.g., Sales Manager)
4. If first-level approves → route to second level (e.g., Finance, VP)
5. Final approval → trigger Update_Quote_Status
6. Rejection at any step → return to rep with rejection reason

```mermaid
flowchart TD
    START([Quote Submitted]) --> L1{Level 1\nApprover}
    L1 -->|Approved| L2{Level 2\nApprover}
    L1 -->|Rejected| REJECT1[Notify Rep\nRevise Quote]
    L2 -->|Approved| FINAL[Update Quote Status\nApproved]
    L2 -->|Rejected| REJECT2[Notify Rep\nRevise Quote]
    FINAL --> END([Quote Approved])
```

---

## 4. Order Fulfillment Processes

### FLOW-004: Custom Assetize Order Flow
**Purpose**: Convert fulfilled orders into billable assets  
**Type**: AutoLaunchedFlow  
**Version**: 1 (customized from standard `o2aFlow`)

**Process Steps**:
1. Order reaches "Activated" or "Fulfilled" status
2. Get Order and OrderItem records
3. For each OrderItem, create corresponding Asset record
4. Link Asset to Account and parent product
5. Set Asset status = "Installed"
6. Trigger entitlement creation

---

### FLOW-005: Schedule Delivery Flow
**Purpose**: Trigger logistics system callout for order delivery scheduling  
**Type**: AutoLaunchedFlow

**Process Steps**:
1. Order is confirmed for fulfillment
2. Gather Order details: ID, line items, delivery address
3. Invoke `LogisticsSystemAdapter.executeCallout()` via Industries Integration Framework
4. If success: Receive tracking reference → update OrderItem.Description
5. If timeout (408): Log error → alert operations team
6. If system error: Retry logic or escalate to manual fulfillment

```mermaid
flowchart TD
    START([Order Ready for Delivery]) --> ADAPTER[LogisticsSystemAdapter\nexecuteCallout]
    ADAPTER -->|Success 2xx| TRACK[saveTrackingReference\nOrderItem.Description = TrackingRef]
    ADAPTER -->|408 Timeout| LOG[Log Timeout Error\nAlert Operations]
    ADAPTER -->|5xx Error| RETRY[Retry or Manual Escalation]
    TRACK --> END([Delivery Scheduled])
```

---

### FLOW-006: Order To Billing Schedule
**Purpose**: Generate billing timeline from order commitments  
**Type**: AutoLaunchedFlow (org-specific + standard `o2bsflows`)

**Process Steps**:
1. Order is activated
2. Read order term, start date, billing frequency from order/product
3. Calculate billing schedule periods (monthly/quarterly/annually)
4. Create BillingSchedule records for each period
5. Link billing schedules to account for invoice generation

---

## 5. Asset Lifecycle Processes

### FLOW-007: Create Renewal New
**Purpose**: Initiate a new subscription term from an expiring asset  
**Type**: AutoLaunchedFlow

**Process Steps**:
1. System detects asset approaching expiry (triggered by Auto_Renew or scheduled job)
2. Get current Asset and related Account/Product data
3. Create a new renewal Opportunity
4. Set opportunity stage = "Renewal Identified"
5. Create renewal Quote linked to new Opportunity
6. Notify account owner of upcoming renewal

---

### FLOW-008: Renewal (Core Renewal Orchestrator)
**Purpose**: Coordinate the full renewal lifecycle  
**Type**: AutoLaunchedFlow

**Process Steps**:
1. Triggered when renewal threshold is crossed (e.g., 90 days before expiry)
2. Check if auto-renew flag is set on asset
3. If auto-renew: invoke `Create_Renewal_New` flow
4. If manual renewal: create task for account owner
5. Update asset renewal status

---

## 6. Delivery Tracking Process

### PROC-001: DeliveryTrackingService Apex
**Purpose**: Real-time delivery status query from Logistics system  
**Interface**: `ProcessIntegrationProviderAdvanced`  
**Named Credential**: `LogisticsSystemNC` (endpoint currently null)

**Process Steps**:
1. Industries Integration Framework invokes `executeCallout(requestGuid, inputRecordId, payload, attributes, httpProvider)`
2. Construct JSON request body with requestGuid and inputRecordId
3. POST to `LogisticsSystemNC/delay/3` endpoint
4. Parse JSON response
5. Return `IntegrationCalloutResponse` with code 202 (success)

**⚠️ Current State**: Named Credential endpoint is null — this process will fail at step 3.

---

## 7. Billing Integration Process

### PROC-002: DFOApexMockService Apex
**Purpose**: Transmit billing events to external billing system  
**Interface**: `ProcessIntegrationProviderAdvanced`  
**Named Credential**: `BillingSystemNC` (endpoint currently null)

**⚠️ Known Defect**: The current implementation creates a success response object then sets error code 500 — the response to Revenue Cloud will be contradictory and may cause downstream issues.

```
Current (buggy):
IntegrationCalloutResponse(true) + setResponseCode(500) → Contradictory state

Required fix:
IntegrationCalloutResponse(false) + setResponseCode(500) → Consistent failure response
```

---

## 8. Process Dependency Map

```mermaid
graph TD
    subgraph Sales
        OPP[Opportunity] --> QFLOW[Quote Flows]
        QFLOW --> APPROVAL[Multi-Level Approval Flow]
        APPROVAL --> ORDFLOW[Order Flows]
    end

    subgraph Fulfillment
        ORDFLOW --> ASSETFLOW[Assetize Order Flow]
        ORDFLOW --> BILLINGFLOW[Billing Schedule Flow]
        ORDFLOW --> DELIVFLOW[Schedule Delivery Flow]
        DELIVFLOW --> LOGADAPTER[LogisticsSystemAdapter Apex]
    end

    subgraph AssetLifecycle
        ASSETFLOW --> ASSET[Asset]
        ASSET --> RENEWFLOW[Renewal Flows]
        RENEWFLOW --> OPP
    end

    subgraph Billing
        BILLINGFLOW --> BILLSVC[DFOApexMockService Apex]
        BILLINGFLOW --> INVOICEFLOW[Invoice Generation Flows]
    end
```
