---
description: Validate and deploy Salesforce metadata to the connected org
---

Deploy metadata to the connected Salesforce org.

1. Validate first: `sf project deploy validate -d force-app/main/default`
2. If validation passes, deploy: `sf project deploy start -d force-app/main/default`
3. Run local tests after deploy
4. Report deployment result

Specific path or metadata type to deploy (optional, defaults to full force-app):
$ARGUMENTS
