# Report Spec: Technical Debt Report

> **Purpose**: Comprehensive catalog of technical debt items with effort estimates and a prioritized remediation backlog.

## Output File

`reports/output/technical-debt-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Technical Debt Report

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Org Analysis Agent  
**Version**: 1.0  

---

## Debt Summary

| Category | Item Count | Total Effort (Days) | Priority Score |
|----------|-----------|--------------------| --------------|
| API Version Upgrades | | | |
| Automation Migration (PB → Flow) | | | |
| Test Coverage Gaps | | | |
| Code Quality Fixes | | | |
| Security Hardening | | | |
| Metadata Cleanup | | | |
| **TOTAL** | | | |

---

## 1. API Version Technical Debt

All metadata below API version 57.0 (Summer '22) should be upgraded.

| Type | Name | Current Version | Target Version | Risk if Not Updated |
|------|------|----------------|----------------|---------------------|

---

## 2. Automation Migration Debt

Process Builders and Workflow Rules are deprecated and must be migrated to Flow.

| Name | Type | Object | Complexity | Estimated Effort | Priority |
|------|------|--------|-----------|-----------------|---------|

---

## 3. Test Coverage Debt

| Class | Current Coverage | Target Coverage | Lines to Cover | Effort |
|-------|-----------------|----------------|---------------|--------|

---

## 4. Code Quality Debt (PMD / Manual Analysis)

| Class | Issue Type | Occurrences | Severity | Fix Effort |
|-------|-----------|-------------|---------|-----------|
| | SOQL in loop | | High | |
| | DML in loop | | High | |
| | Missing with sharing | | Medium | |
| | System.debug | | Low | |

---

## 5. Security Debt

| Finding | Component | Risk | Remediation | Effort |
|---------|-----------|------|------------|--------|

---

## 6. Metadata Cleanup Debt

| Category | Item | Action | Effort |
|----------|------|--------|--------|
| Orphaned object | | Delete or archive | Low |
| Unused custom field | | Deprecate | Low |
| Duplicate validation rule | | Remove | Low |
| Unused Apex class | | Archive | Low |

---

## 7. Remediation Backlog (Prioritized)

| Rank | Item | Category | Effort | Impact | Sprint |
|------|------|----------|--------|--------|--------|
| 1 | | Security | | Critical | Sprint 1 |
| 2 | | Test Coverage | | High | Sprint 1 |
| 3 | | PB Migration | | High | Sprint 2 |

---

## 8. Debt Burn-Down Plan

| Quarter | Focus | Items to Complete | Expected State |
|---------|-------|------------------|----------------|
| Q1 | Security & Critical | | |
| Q2 | Coverage & Quality | | |
| Q3 | Migration & Cleanup | | |
| Q4 | API Versions | | |
```
