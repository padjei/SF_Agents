---
description: Retrieve Salesforce metadata from the connected org
---

Retrieve metadata from the connected org:

```bash
sf project retrieve start -d force-app/main/default
```

Or retrieve specific metadata types:
```bash
sf project retrieve start --metadata "ApexClass,CustomObject,LightningComponentBundle"
```

Metadata types to retrieve (optional, defaults to full force-app):
$ARGUMENTS
