---
description: Scaffold, develop, test, and deploy a new Salesforce feature
---

Build a new Salesforce feature using the `new-dev` sub-agent. Follow the full development lifecycle:

1. Understand requirements (clarify if needed)
2. Check existing patterns in `force-app/main/default/`
3. Scaffold all metadata files with correct structure and API version 67.0
4. Implement business logic in Apex / LWC / Flow / metadata
5. Generate comprehensive test class with 85%+ coverage
6. Validate: `sf project deploy validate`
7. Deploy: `sf project deploy start`
8. Run tests: `sf apex run test --test-level RunLocalTests`

What to build:
$ARGUMENTS
