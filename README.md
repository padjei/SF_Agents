# Salesforce Claude Code Multi-Agent System

A production-ready Claude Code setup for Salesforce CoEs, SIs, and Architects — **4 AI agent streams** covering the full org lifecycle: security analysis, reverse engineering, PR review, and new development.

[![Salesforce API](https://img.shields.io/badge/Salesforce_API-v67.0-blue)](https://developer.salesforce.com)
[![Claude](https://img.shields.io/badge/Powered_by-Claude_Opus_4.8-orange)](https://anthropic.com)
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)

---

## What's Inside

```
sdlc/
├── CLAUDE.md                          # Project context loaded by all agents
├── .claude/
│   ├── settings.json                  # Auto-approve, model, permissions
│   ├── agents/                        # 4 sub-agent definitions
│   │   ├── org-analysis.md            # Stream 1: Security + health
│   │   ├── reverse-engineer.md        # Stream 2: Documentation
│   │   ├── pr-review.md               # Stream 3: Code review
│   │   └── new-dev.md                 # Stream 4: New development
│   ├── commands/                      # Slash commands
│   │   ├── org-analysis.md
│   │   ├── reverse-engineer.md
│   │   ├── sf-pr-review.md
│   │   ├── sf-new-dev.md
│   │   ├── sf-deploy.md
│   │   ├── sf-test.md
│   │   └── sf-retrieve.md
│   ├── skills/                        # Reusable knowledge files
│   │   ├── apex-best-practices/SKILL.md
│   │   ├── security-analysis/SKILL.md
│   │   ├── soql-optimization/SKILL.md
│   │   ├── lwc-patterns/SKILL.md
│   │   └── metadata-patterns/SKILL.md
│   ├── hooks/                         # Pre/post tool automation
│   │   ├── pre-tool-safety.sh         # Blocks destructive commands
│   │   ├── post-deploy.sh             # Logs deploy results
│   │   ├── post-test.sh               # Logs test results
│   │   └── session-log.sh             # Archives session summary
│   └── plugins/
│       ├── README.md
│       └── distribution.md            # Distribution plugin
├── reports/                           # Report specs + output
│   ├── org-analysis-report.md
│   ├── security-report.md
│   ├── architecture-report.md
│   ├── requirements-report.md
│   ├── process-flow-report.md
│   ├── data-dictionary-report.md
│   ├── integration-map-report.md
│   ├── feature-inventory-report.md
│   ├── technical-debt-report.md
│   ├── pr-review-report.md
│   └── output/                        # Generated reports (date-stamped)
├── docs/
│   └── salesforce-claude-agents-guide.html   # Interactive user guide
└── force-app/main/default/            # Salesforce metadata
```

---

## The 4 Agent Streams

| Stream | Agent | Model | Invoke | Purpose |
|--------|-------|-------|--------|---------|
| 1 | `org-analysis` | Claude Opus 4.8 + adaptive thinking | `/org-analysis` | Security audit, health check, PMD analysis, gov limit risks |
| 2 | `reverse-engineer` | Claude Opus 4.8 + adaptive thinking | `/reverse-engineer` | Generate BRD, architecture, process flows, data dictionary, integration map |
| 3 | `pr-review` | Claude Sonnet 4.6 | `/sf-pr-review` | Review Apex, LWC, metadata, Flows — Approve/Block verdict |
| 4 | `new-dev` | Claude Sonnet 4.6 | `/sf-new-dev` | Scaffold, implement, test, and deploy new Salesforce features |

---

## Quick Start

### Prerequisites
- [Claude Code CLI](https://claude.ai/code) installed: `npm install -g @anthropic-ai/claude-code`
- [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli) installed
- Anthropic API key
- Salesforce org connected: `sf org login web --alias my-org`

### Run Your First Analysis

```bash
# 1. Clone this repo
git clone https://github.com/srinipusuluri/salesforce_claude_agents.git
cd salesforce_claude_agents/sdlc

# 2. Connect your Salesforce org
sf org login web --alias my-org

# 3. Start Claude Code — agents load automatically
claude

# 4. Inside Claude Code session:
/org-analysis              # Full security + health audit → reports/output/
/reverse-engineer          # Generate all documentation → reports/output/
/sf-pr-review              # Review current branch vs main
/sf-new-dev "description"  # Build new Salesforce feature
```

---

## Slash Commands

| Command | Description |
|---------|-------------|
| `/org-analysis` | Full org security, quality, scalability analysis |
| `/reverse-engineer` | Generate all documentation artifacts |
| `/sf-pr-review` | Review current branch changes |
| `/sf-new-dev [desc]` | Scaffold and deploy new feature |
| `/sf-deploy [path]` | Validate + deploy metadata |
| `/sf-test [class]` | Run Apex tests + coverage |
| `/sf-retrieve [types]` | Pull metadata from org |

---

## Skills

Skill files in `.claude/skills/` are reference knowledge loaded by agents:

| Skill | Purpose |
|-------|---------|
| `apex-best-practices` | Bulkification, sharing, error handling, governor limits, live org lessons |
| `security-analysis` | OWASP Top 10 for Salesforce, SOQL injection, CRUD/FLS, XSS |
| `soql-optimization` | Index usage, selective queries, N+1 anti-pattern |
| `lwc-patterns` | Container/presentational split, wire service, security |
| `metadata-patterns` | XML templates, package.xml, deployment conventions |

---

## Report Templates

All agent outputs follow structured specs in `reports/`. Generated reports land in `reports/output/` with date stamps.

| Report | Agent | Artifact |
|--------|-------|----------|
| Org Analysis | org-analysis | Security score, findings, remediation roadmap |
| Security Report | org-analysis | OWASP mapping, PMD results |
| Architecture Doc | reverse-engineer | ERD, Mermaid diagrams, integration graph |
| Business Requirements | reverse-engineer | BRD reverse-engineered from metadata |
| Process Flow | reverse-engineer | Automation map with Mermaid flowcharts |
| Data Dictionary | reverse-engineer | Object/field inventory with business definitions |
| Integration Map | reverse-engineer | Named Credentials, callout classes, risk assessment |
| Feature Inventory | reverse-engineer | Complete customization catalog |
| Technical Debt | reverse-engineer | Debt backlog with effort estimates |
| PR Review | pr-review | Verdicted code review (Approve/Block) |

---

## Security Configuration

The system is pre-configured with **auto-approve** for all operations **except** destructive deletes:

```json
{
  "permissions": {
    "allow": ["Bash(*)", "Read(*)", "Write(*)", "Edit(*)", "mcp__salesforce-dx__*"],
    "deny":  ["Bash(rm -rf*)", "Bash(rmdir*)", "Bash(sf org delete*)", "mcp__salesforce-dx__delete_org"]
  }
}
```

The `pre-tool-safety.sh` hook provides a second protection layer — it scans every Bash command before execution and blocks destructive patterns.

---

## User Guide

Open `docs/salesforce-claude-agents-guide.html` in a browser for the full interactive user guide — covers all streams, use cases by persona (CoE, SI, Architect, Developer), configuration reference, and tips.

---

## Sample Generated Reports (Live Org)

The `reports/output/` directory contains reports generated from a real Revenue Cloud / OmniStudio org (2026-06-24):

| Report | Key Findings |
|--------|-------------|
| `org-analysis-20260624.md` | Health score 5.8/10 · 3 Critical · 4 High · 3 Medium |
| `feature-inventory-20260624.md` | 408 Apex classes · 4 triggers · 100+ flows · OmniStudio v262 |
| `architecture-20260624.md` | Revenue Cloud + CLM + 3 external integrations (all non-functional) |
| `requirements-20260624.md` | 7 FRs · 4 BRs · Q2C + CLM + logistics domain |
| `process-flow-20260624.md` | 8 documented flows · Q2C Mermaid diagram |
| `integration-map-20260624.md` | 4 Named Credentials ALL with null endpoints |
| `data-dictionary-20260624.md` | Order/Contract/OrderItem custom field inventory |
| `technical-debt-20260624.md` | 18 debt items · 54 person-hours to resolve |

---

## License

MIT License — free to use, fork, and extend for any Salesforce org.

---

## Author

Built by [Prince Adjei](https://www.linkedin.com/in/princeaadjei/) — Platform Engineer.

*Powered by Claude Opus 4.8 · Salesforce API v67.0*
