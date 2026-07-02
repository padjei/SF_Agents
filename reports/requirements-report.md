# Report Spec: Business Requirements Document

> **Purpose**: BRD reverse-engineered from Salesforce org metadata — translates what was built into business requirements.

## Output File

`reports/output/requirements-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Business Requirements Document

**System**: {Org name / project name}  
**Prepared By**: Claude Reverse Engineering Agent  
**Date**: {YYYY-MM-DD}  
**Version**: 1.0 (Reverse Engineered)  
**Status**: Draft — Requires Business Validation  

---

## Disclaimer

This document was reverse-engineered from Salesforce org metadata by the Claude Reverse Engineering Agent. It represents an interpretation of what was built, not necessarily the original design intent. All requirements should be validated with business stakeholders.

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
10. Feature Matrix

---

## 1. Executive Overview

{High-level description of what the Salesforce implementation does for the business}

---

## 2. Business Context

**Industry**: {Inferred from object model — e.g., Financial Services, Healthcare, Retail}  
**Business Domains Served**: {Sales, Service, Marketing, Finance, Operations, etc.}  
**User Count (approx.)**: {from User query}  
**Implementation Complexity**: {Simple / Moderate / Complex / Enterprise}  

---

## 3. Feature Inventory by Domain

### 3.1 Sales Domain
| Feature | Objects/Components | Description | Status |
|---------|-------------------|-------------|--------|

### 3.2 Service Domain
{Same format}

### 3.3 {Additional Domains}

---

## 4. Functional Requirements

### FR-{NNN}: {Requirement Title}

**Domain**: {Sales / Service / Operations / etc.}  
**Source**: {Object: {ObjectName} / Field: {FieldName} / Flow: {FlowName}}  
**Description**: {What the system must do, in business terms}  
**Acceptance Criteria**:
- {criterion 1}
- {criterion 2}

---

## 5. Business Rules

### BR-{NNN}: {Rule Name}

| Field | Value |
|-------|-------|
| Source | Validation Rule: {name} / Formula Field: {name} |
| Object | {Object API name} |
| Rule | {Business rule in plain English} |
| Enforcement | {How it's enforced in the system} |

---

## 6. User Roles & Access

| Role | Profile/Permission Set | Key Capabilities | Data Access |
|------|----------------------|-----------------|------------|

---

## 7. Automation Requirements

| ID | Process Name | Trigger | Steps | Business Purpose |
|----|-------------|---------|-------|----------------|

---

## 8. Integration Requirements

| Integration | Business Purpose | Direction | Frequency | Data Exchanged |
|------------|-----------------|-----------|-----------|---------------|

---

## 9. Non-Functional Requirements

| Requirement | Description | Current State |
|-------------|-------------|--------------|
| Performance | Response time targets | {from governor limit analysis} |
| Security | Data classification | {from sharing model} |
| Availability | Uptime requirement | Salesforce SLA |
| Scalability | Expected data volume | {from record counts} |

---

## 10. Feature Matrix

| Feature | Domain | Complexity | Status | Users Impacted |
|---------|--------|-----------|--------|---------------|
```
