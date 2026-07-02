# Report Spec: Process Flow Document

> **Purpose**: Documents all automated business processes reverse-engineered from Flows, Approval Processes, Triggers, and legacy automations.

## Output File

`reports/output/process-flow-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Business Process Flow Document

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Table of Contents
1. Process Inventory Summary
2. Record-Triggered Flows
3. Screen Flows (User-Initiated)
4. Scheduled Flows
5. Approval Processes
6. Trigger-Based Processes
7. Legacy Automations (Workflow / Process Builder)
8. Process Dependency Map

---

## 1. Process Inventory Summary

| Process Name | Type | Object | Trigger | Status | Complexity |
|-------------|------|--------|---------|--------|-----------|
| | Record-Triggered Flow | | | Active | |
| | Screen Flow | | | Active | |
| | Approval Process | | | Active | |
| | Apex Trigger | | | Active | |

---

## 2. Record-Triggered Flows

### FLOW-{NNN}: {Flow Label}

**Object**: {Object API name}  
**Trigger**: {Before Save / After Save / Before Delete}  
**Entry Criteria**: {Plain English — e.g., "When Status changes to 'Closed'"}  
**Run As**: System / User  

**Process Steps**:
1. {Step 1: What happens, e.g., "Get related Account record"}
2. {Step 2: Decision — If X then Y, else Z}
3. {Step 3: Update field on current record}
4. {Step 4: Send email alert to owner}

**Business Purpose**: {What business problem this solves}

**Mermaid Diagram**:
```mermaid
flowchart TD
    START([Record Created/Updated]) --> CHECK{Entry Criteria Met?}
    CHECK -->|Yes| GET[Get Related Data]
    CHECK -->|No| END([Skip])
    GET --> DECISION{Condition}
    DECISION -->|True| ACTION1[Action 1]
    DECISION -->|False| ACTION2[Action 2]
    ACTION1 --> END2([Complete])
    ACTION2 --> END2
```

---

## 3. Screen Flows (User-Initiated)

### FLOW-{NNN}: {Flow Label}

**Entry Point**: {Quick Action / Lightning Page / App Launcher}  
**Object Context**: {Record page context if any}  

**Screens**:
1. Screen 1: {Title} — {input fields collected}
2. Screen 2: {Title} — {confirmation or additional inputs}

**Process**:
{Numbered steps for the flow logic}

**Outcome**: {What happens when the user completes the flow}

---

## 4. Scheduled Flows

### FLOW-{NNN}: {Flow Label}

**Schedule**: {Daily / Weekly / specific time}  
**Object**: {Object being processed}  
**Batch Size**: {records processed per run}  
**Purpose**: {Business purpose}  

---

## 5. Approval Processes

### APRV-{NNN}: {Process Name}

**Object**: {Object}  
**Entry Criteria**: {When a record enters this process}  
**Submitter(s)**: {Who can submit}  

**Approval Steps**:
| Step | Approver | Criteria | Approve Action | Reject Action |
|------|----------|---------|----------------|--------------|
| 1 | {Role/User} | | | |

**Final Approval Actions**: {Email, field update, etc.}  
**Final Rejection Actions**: {Email, field update, etc.}  

---

## 6. Trigger-Based Processes

### TRIG-{NNN}: {Trigger Name} on {Object}

**Events**: {before/after insert/update/delete}  
**Handler Class**: {TriggerHandler class name}  

**Process**:
{What the trigger does in plain business English}

---

## 7. Legacy Automations

### WF-{NNN}: {Workflow Rule Name}
**Object**: {Object}  
**Criteria**: {When it fires}  
**Actions**: {Field update / email / task / outbound message}  
**Migration Recommendation**: {Replace with: specific Flow description}

---

## 8. Process Dependency Map

{Which processes fire together or chain — e.g., Trigger fires → updates field → Flow fires on field change}

```mermaid
graph TD
    TRIG1[Trigger: OpportunityTrigger] -->|updates field| FLOW1[Flow: Update Related Account]
    FLOW1 -->|creates task| TASK[Task Assignment]
    APRV1[Approval: Discount Approval] -->|on approval| FLOW2[Flow: Notify Finance]
```
```
