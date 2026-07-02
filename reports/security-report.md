# Report Spec: Security Analysis Report

> **Purpose**: Deep-dive security report. Generated as part of org analysis or as standalone security assessment.

## Output File

`reports/output/security-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Security Assessment Report

**Org**: {org alias}  
**Date**: {YYYY-MM-DD}  
**Assessor**: Claude Security Analysis Agent  
**Scope**: {Full Org / Apex Only / Permissions Only}  

---

## Executive Summary

{Risk rating: Critical/High/Medium/Low. Key findings. Immediate actions required.}

---

## 1. OWASP Top 10 for Salesforce Mapping

| OWASP Category | Status | Findings |
|----------------|--------|---------|
| A01 Broken Access Control | ❌ | 3 issues |
| A02 Cryptographic Failures | ✅ | None |
| ... | | |

---

## 2. Permission & Access Control Analysis

### 2.1 Users with Administrative Privileges
| User | Profile | Modify All | View All | Last Login | Risk |
|------|---------|-----------|---------|------------|------|

### 2.2 Expired / Stale Users
| User | Last Login | Days Inactive | Licenses | Action Required |
|------|-----------|--------------|---------|----------------|

### 2.3 Permission Set Security
{Tabular listing of dangerous permission set assignments}

---

## 3. Apex Code Security Findings

### 3.1 SOQL Injection Vulnerabilities
{File:line — code snippet — risk description — fix}

### 3.2 Missing Sharing Declarations
{File list with class name and recommendation}

### 3.3 CRUD/FLS Violations
{File:line — DML/SOQL type — missing check — fix}

### 3.4 Hardcoded Values
{File:line — hardcoded value type — recommendation}

---

## 4. Connected App & OAuth Security

{Table of all connected apps with security assessment}

---

## 5. PMD Static Analysis Results

| Rule | Category | Class | Line | Description | Severity |
|------|----------|-------|------|-------------|---------|

---

## 6. Security Remediation Plan

| ID | Finding | Severity | Fix Approach | Effort | Priority |
|----|---------|----------|-------------|--------|---------|
```
