# Salesforce SDLC Multi-Agent System

This project is a Salesforce DX workspace powered by a 4-stream Claude Code multi-agent system for full org lifecycle management: analysis, reverse engineering, code review, and new development.

## Project

- **SF API Version**: 67.0
- **Project name**: sdlc
- **Metadata root**: `force-app/main/default/`
- **Scratch org config**: `config/project-scratch-def.json`
- **Manifest**: `manifest/package.xml`

## Salesforce CLI

Always use `sf` (not `sfdx`) for all commands. Default target org is set in `.sf/config.json`.

```bash
sf org list                                    # list all orgs
sf project deploy start -d force-app           # deploy metadata
sf project retrieve start -d force-app         # retrieve metadata
sf apex run test --test-level RunLocalTests    # run tests
sf org open                                    # open default org
```

## Agent Streams

### Stream 1 — Org Analysis (`/org-analysis`)
Scans org for security vulnerabilities, permission misconfigurations, API usage, governor limit risks, technical debt, and improvement opportunities. Outputs a structured report using the spec in `reports/org-analysis-report.md`.

Invoke: `/org-analysis` or spawn agent `org-analysis`

### Stream 2 — Reverse Engineering (`/reverse-engineer`)
Generates business artifacts from existing org metadata: requirements documents, feature inventories, architecture diagrams, process flow documents. Report specs are in `reports/`.

Invoke: `/reverse-engineer` or spawn agent `reverse-engineer`

### Stream 3 — PR Review (`/sf-pr-review`)
Reviews pull requests for Apex classes, triggers, LWC, Aura components, metadata XML, and flows. Checks for security, best practices, test coverage, and Salesforce-specific patterns.

Invoke: `/sf-pr-review` or spawn agent `pr-review`

### Stream 4 — New Dev (`/sf-new-dev`)
Scaffolds, develops, tests, and deploys new Salesforce features. Follows org patterns, enforces coding standards, generates test classes, and validates before deployment.

Invoke: `/sf-new-dev` or spawn agent `new-dev`

## Skills

Every subdirectory under `.claude/skills/` that contains a `SKILL.md` is
**auto-discovered and invocable at runtime** — Claude Code loads them from the
folder, not from this list. There are **92** skills installed; pick the most
specific one whose description matches the task. This section is a domain map,
not the source of truth (the folder is).

| Domain | Count | Prefix / examples |
|--------|-------|-------------------|
| Platform (metadata, Apex, objects, fields, SOQL, tracing) | 26 | `platform-*` (e.g. `platform-apex-generate`, `platform-soql-query`, `platform-metadata-deploy`) |
| Experience Cloud & LWC / UI bundles | 13 | `experience-*` (e.g. `experience-lwc-generate`, `experience-ui-bundle-*`) |
| DX / DevOps (Code Analyzer, org mgmt, test pipelines) | 10 | `dx-*` (e.g. `dx-code-analyzer-run`, `dx-org-manage`) |
| Data Cloud (Data 360) | 9 | `data360-*` (e.g. `data360-query`, `data360-segment`) |
| OmniStudio | 8 | `omnistudio-*` (e.g. `omnistudio-flexcard-generate`) |
| Agentforce | 5 | `agentforce-*` (e.g. `agentforce-generate`, `agentforce-test`) |
| Integration & eventing | 4 | `integration-*` |
| Mobile | 3 | `mobile-*` |
| Design systems (SLDS) | 3 | `design-systems-*` |
| Commerce (B2B) | 3 | `commerce-*` |
| Diagrams | 2 | `external-diagram-*` |
| Core coding standards | 5 | `apex-best-practices`, `security-analysis`, `metadata-patterns`, `soql-optimization`, `lwc-patterns` |
| Automation | 1 | `automation-flow-generate` |

> Note: each skill lives at `.claude/skills/<name>/SKILL.md` (a directory), **not**
> a flat `.claude/skills/<name>.md` file. Invoke by name (e.g. the `apex-best-practices`
> skill), not by file path.

## Report Templates

All report output follows specs in `reports/`:

| Template | Used By |
|----------|---------|
| `reports/org-analysis-report.md` | Stream 1 |
| `reports/security-report.md` | Stream 1 |
| `reports/architecture-report.md` | Stream 2 |
| `reports/requirements-report.md` | Stream 2 |
| `reports/process-flow-report.md` | Stream 2 |
| `reports/pr-review-report.md` | Stream 3 |

## Hooks

| Hook | Trigger | Action |
|------|---------|--------|
| `pre-tool-safety.sh` | Any Bash call | Blocks destructive delete commands |
| `post-deploy.sh` | After deploy | Logs deployment result |
| `post-test.sh` | After Apex test | Summarizes test results |
| `session-log.sh` | Session end | Archives activity log |

## Commands

| Command | Description |
|---------|-------------|
| `/org-analysis` | Start org analysis session |
| `/reverse-engineer` | Start reverse engineering session |
| `/sf-pr-review` | Start PR review session |
| `/sf-new-dev` | Start new development session |
| `/sf-deploy` | Deploy current metadata to org |
| `/sf-test` | Run Apex tests |
| `/sf-retrieve` | Retrieve metadata from org |

## Conventions

- Never use `System.debug` in production Apex — use custom logging framework
- All Apex classes require minimum 85% test coverage
- Triggers must follow trigger handler pattern (`force-app/main/default/triggers/`)
- LWC: follow the container/presentational component split
- SOQL: always use bind variables, never string concatenation
- All new metadata deployed via scratch org first, then packaging
- Use `sf project deploy validate` before `deploy start` on production
