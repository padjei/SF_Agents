# Report Spec: Architecture Document

> **Purpose**: Technical architecture document reverse-engineered from org metadata.

## Output File

`reports/output/architecture-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Architecture Document

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Table of Contents
1. System Overview
2. Data Architecture (Entity Model)
3. Application Layer
4. Automation Architecture
5. Integration Architecture
6. Security Architecture
7. Component Inventory
8. Technical Debt Summary

---

## 1. System Overview

{2-3 paragraph description of what the org does based on its metadata}

**Platform**: Salesforce (API v{X})  
**Custom Objects**: {count}  
**Apex Classes**: {count}  
**LWC Components**: {count}  
**Active Flows**: {count}  
**Installed Packages**: {list}  

---

## 2. Data Architecture

### 2.1 Core Objects
{Standard objects with significant customization}

### 2.2 Custom Object Model

| Object | Label | Purpose | Key Relationships | Record Count |
|--------|-------|---------|-------------------|-------------|

### 2.3 Entity Relationship Diagram (ERD)

```mermaid
erDiagram
    Account ||--o{ Contact : has
    Account ||--o{ Opportunity : has
    {CustomObject}__c ||--o{ {RelatedObject}__c : relates_to
```

### 2.4 Data Flow Summary
{How records flow between objects — e.g., Lead → Opportunity → Order}

---

## 3. Application Layer

### 3.1 Apex Class Inventory

| Class | Purpose | Sharing | Lines | Test Class | Coverage |
|-------|---------|---------|-------|------------|---------|

### 3.2 Trigger Architecture

| Trigger | Object | Events | Handler Class | Status |
|---------|--------|--------|--------------|--------|

### 3.3 LWC Component Inventory

| Component | Purpose | Target | Apex Controller |
|-----------|---------|--------|----------------|

---

## 4. Automation Architecture

### 4.1 Flow Inventory

| Flow Name | Type | Trigger Object | Entry Criteria | Status |
|-----------|------|---------------|----------------|--------|

### 4.2 Approval Processes

| Process Name | Object | Entry Criteria | Approvers | Steps |
|-------------|--------|----------------|-----------|-------|

### 4.3 Legacy Automations (Process Builders / Workflow Rules)

| Name | Type | Object | Status | Migration Recommendation |
|------|------|--------|--------|-----------------------|

---

## 5. Integration Architecture

### 5.1 External Integrations

| Integration | Type | Direction | Named Credential | Frequency |
|------------|------|-----------|-----------------|-----------|

### 5.2 Inbound APIs
{REST resources, SOAP WSDL, Bulk API usage}

### 5.3 Integration Diagram

```mermaid
graph LR
    SF[Salesforce Org] -->|REST API| ERP[ERP System]
    SF -->|Callout| PAYMENT[Payment Gateway]
    CRM_INPUT -->|Bulk API| SF
```

---

## 6. Security Architecture

### 6.1 Sharing Model Summary

| Object | OWD Internal | OWD External | Sharing Rules |
|--------|-------------|-------------|--------------|

### 6.2 Profile & Permission Set Matrix
{Summary of key profiles and what they can access}

---

## 7. Component Inventory Summary

| Component Type | Count | Notes |
|---------------|-------|-------|
| Custom Objects | | |
| Apex Classes | | |
| Apex Triggers | | |
| LWC | | |
| Aura | | |
| Active Flows | | |
| Permission Sets | | |
| Installed Packages | | |

---

## 8. Technical Debt Summary

| Debt Item | Count | Severity | Recommendation |
|-----------|-------|----------|---------------|
| Metadata below API v50 | | Medium | Upgrade |
| Active Process Builders | | High | Migrate to Flow |
| Low test coverage classes | | High | Add tests |
```
