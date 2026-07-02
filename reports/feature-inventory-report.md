# Report Spec: Feature Inventory Report

> **Purpose**: Complete inventory of all Salesforce features and customizations in the org, organized by business domain.

## Output File

`reports/output/feature-inventory-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Feature Inventory

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## Summary Counts

| Category | Count |
|----------|-------|
| Custom Objects | |
| Custom Fields (total) | |
| Apex Classes | |
| Apex Triggers | |
| Lightning Web Components | |
| Aura Components | |
| Visualforce Pages | |
| Active Flows | |
| Active Approval Processes | |
| Active Workflow Rules | |
| Active Process Builders | |
| Permission Sets | |
| Custom Profiles | |
| Installed Packages | |
| Reports | |
| Dashboards | |
| Custom Report Types | |
| Email Templates | |
| Custom Labels | |
| Custom Settings | |
| Custom Metadata Types | |
| Named Credentials | |
| Remote Site Settings | |

---

## 1. Installed Packages

| Package Name | Publisher | Version | Install Date | Namespace | Category |
|-------------|-----------|---------|-------------|-----------|---------|

---

## 2. Custom Objects by Domain

### Sales Domain
| Object | Label | Purpose | Records | Key Fields | Relationships |
|--------|-------|---------|---------|-----------|--------------|

### Service Domain
{Same format}

### Operations / Back Office
{Same format}

### Configuration / Reference Objects
{Same format — custom settings, custom metadata types}

---

## 3. Automation Features

### Flows (Active)
| Flow Name | Type | Object | Complexity | Business Purpose |
|----------|------|--------|-----------|----------------|

### Approval Processes
| Process | Object | Steps | Usage |
|---------|--------|-------|-------|

---

## 4. User Interface Features

### Lightning Apps
| App Name | Navigation Items | Profiles |
|----------|----------------|---------|

### Custom Tabs
| Tab | Object/Page | Type |
|-----|------------|------|

### Lightning Pages (App/Record/Home)
| Page | Type | Object | Components |
|------|------|--------|-----------|

---

## 5. Analytics Features

| Category | Count | Notable Items |
|----------|-------|--------------|
| Reports | | |
| Dashboards | | |
| Custom Report Types | | |

---

## 6. Apex Code Summary

| Class | Type | Purpose | Lines | Coverage |
|-------|------|---------|-------|---------|
| | Service | | | |
| | Controller | | | |
| | Trigger Handler | | | |
| | Batch | | | |
| | Schedulable | | | |
| | Queueable | | | |
| | Test | | | |

---

## 7. Feature Adoption Assessment

| Feature | Available | Configured | In Use | Recommendation |
|---------|-----------|-----------|--------|---------------|
| Einstein Analytics | | | | |
| Chatter | | | | |
| Communities/Experience | | | | |
| CPQ | | | | |
| Field Service | | | | |
| Pardot/Marketing Cloud | | | | |
```
