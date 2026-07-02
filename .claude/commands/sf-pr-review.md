---
description: Review a Salesforce pull request or code branch for security, best practices, and quality
---

Perform a thorough code review using the `pr-review` sub-agent. Review all changed Salesforce files on the current branch compared to main.

Steps:
1. `git diff --name-only origin/main...HEAD` — identify changed files
2. Review each file type: Apex classes/triggers, LWC, Aura, metadata XML, Flows, Permission Sets
3. Run Apex tests if any `.cls` or `.trigger` files changed
4. Generate structured report with ratings (Critical/High/Medium/Low) and a final verdict

Output saved to `reports/output/pr-review-{branch}-{date}.md`.

Branch or PR to review (optional):
$ARGUMENTS
