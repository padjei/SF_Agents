---
description: Run Apex tests and report coverage
---

Run Apex tests for the project:

```bash
sf apex run test --test-level RunLocalTests --result-format human --code-coverage -w 30
```

Report:
- Pass/fail counts
- Coverage per class
- Any failing test details with error messages

Test class or level to run (optional):
$ARGUMENTS
