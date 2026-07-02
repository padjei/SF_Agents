---
description: Reverse engineer a Salesforce org into business artifacts (requirements, architecture, process flows)
---

Run a complete reverse engineering analysis of the Salesforce org using the `reverse-engineer` sub-agent. Generate the following artifacts:

1. **Feature Inventory** — all custom objects, fields, automations, installed packages
2. **Business Requirements Document (BRD)** — derived from object model, validation rules, automations
3. **Architecture Document** — entity relationships, integrations, Apex class responsibilities
4. **Process Flow Document** — all active Flows, Approval Processes, automations as business process steps
5. **Data Dictionary** — every custom object with full field inventory

Save each artifact to `reports/output/{artifact-type}-{date}.md` following the specs in `reports/`.

Specify which artifact(s) to generate if needed:
$ARGUMENTS
