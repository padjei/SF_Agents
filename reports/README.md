# Reports

This folder contains report specification templates used by the Claude Code agents to generate structured output.

## Report Specs (Templates)

| File | Used By | Description |
|------|---------|-------------|
| `org-analysis-report.md` | org-analysis agent | Org security, quality, coverage, debt analysis |
| `security-report.md` | org-analysis agent | Deep security assessment (OWASP, permissions, code) |
| `architecture-report.md` | reverse-engineer agent | ERD, Apex map, integrations, security model |
| `requirements-report.md` | reverse-engineer agent | Reverse-engineered BRD from metadata |
| `process-flow-report.md` | reverse-engineer agent | All automated processes with Mermaid flowcharts |
| `data-dictionary-report.md` | reverse-engineer agent | Object/field level data dictionary |
| `integration-map-report.md` | reverse-engineer agent | All integration touchpoints documented |
| `feature-inventory-report.md` | reverse-engineer agent | Complete org feature catalog by domain |
| `technical-debt-report.md` | org-analysis agent | Debt catalog with prioritized backlog |
| `pr-review-report.md` | pr-review agent | Code review with verdict |

## Generated Output

All agent-generated reports are saved to `reports/output/` with date-stamped filenames:

```
reports/output/
├── org-analysis-20260624.md
├── security-20260624.md
├── architecture-20260624.md
├── requirements-20260624.md
├── process-flow-20260624.md
├── data-dictionary-20260624.md
├── integration-map-20260624.md
├── feature-inventory-20260624.md
├── technical-debt-20260624.md
├── pr-review-feature-branch-20260624.md
├── deploy-logs/
├── test-logs/
└── session-logs/
```

## Usage

Run any agent stream to generate reports:
- `/org-analysis` → org-analysis, security, technical-debt reports
- `/reverse-engineer` → all 7 reverse engineering documents
- `/sf-pr-review` → pr-review report
