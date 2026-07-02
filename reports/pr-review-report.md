# Report Spec: Pull Request Review Report

> **Purpose**: Structured output from the PR Review agent for Salesforce code changes.

## Output File

`reports/output/pr-review-{branch}-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce PR Review Report

**Branch**: {branch name}  
**Reviewer**: Claude PR Review Agent  
**Date**: {YYYY-MM-DD}  
**Files Reviewed**: {count}  
**Verdict**: {APPROVE / APPROVE WITH COMMENTS / REQUEST CHANGES / BLOCK}  

---

## Summary

| Metric | Value |
|--------|-------|
| Files Changed | {n} |
| Critical Issues | {n} |
| High Issues | {n} |
| Medium Issues | {n} |
| Low / Suggestions | {n} |
| Apex Test Result | Pass / Fail / Not Run |
| Avg. Test Coverage | {X}% |

**Overall Verdict**: {Approve / Approve with Comments / Request Changes / Block}

**Verdict Rationale**: {1-2 sentences explaining the decision}

---

## Critical Issues (Must Fix Before Merge)

### PR-CRIT-{NNN}: {Issue Title}

| Field | Value |
|-------|-------|
| File | `{filename}` |
| Line | {line number} |
| Category | {Security / Governor Limits / Data Integrity / Test Coverage} |

**Problem**: {What the issue is and why it matters}

**Code**:
```apex
// Problematic code here
```

**Fix**:
```apex
// Corrected code here
```

---

## High Priority Issues (Should Fix)

{Same format as Critical}

---

## Medium Priority Issues (Consider Fixing)

| ID | File | Line | Description | Recommendation |
|----|------|------|-------------|---------------|

---

## Suggestions / Nits

| File | Line | Suggestion |
|------|------|-----------|

---

## Test Coverage Report

| Class | Lines Covered | Total Lines | Coverage % | Result |
|-------|---------------|-------------|-----------|--------|

---

## Changed Files Summary

| File | Type | Lines Added | Lines Removed | Review Notes |
|------|------|-------------|--------------|-------------|

---

## Apex Test Results

**Status**: {Pass / Fail}  
**Tests Run**: {n}  
**Failures**: {n}  

{If failures, list each failing test with error message}

---

## Final Verdict

{APPROVE / APPROVE WITH COMMENTS / REQUEST CHANGES / BLOCK}

{Detailed rationale. What needs to change before merge if not approved.}
```
