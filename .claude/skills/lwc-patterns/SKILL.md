# LWC (Lightning Web Component) Patterns

## Component Architecture
- **Container components**: handle data, wire adapters, imperative Apex, state
- **Presentational components**: receive data via `@api`, emit events, no Apex calls
- Name: `kebab-case` folder/tag, `camelCase` JavaScript class

## Data Binding
```html
<!-- One-way (parent → child via @api) -->
<c-child-comp title={parentTitle}></c-child-comp>

<!-- Event (child → parent) -->
<c-child-comp onactiondone={handleActionDone}></c-child-comp>
```

## Wire Service (Preferred over Imperative)
```javascript
import { wire } from 'lwc';
import getContacts from '@salesforce/apex/ContactController.getContacts';

@wire(getContacts, { accountId: '$recordId' })
contacts;
// contacts.data / contacts.error auto-updated on recordId change
```

## Imperative Apex (When wire doesn't fit)
```javascript
import getContacts from '@salesforce/apex/ContactController.getContacts';

async connectedCallback() {
    try {
        this.contacts = await getContacts({ accountId: this.recordId });
    } catch (error) {
        this.error = error;
    }
}
```

## Events — Custom Events
```javascript
// Child: dispatch
this.dispatchEvent(new CustomEvent('recordsaved', {
    detail: { recordId: this.recordId },
    bubbles: true,
    composed: false  // false = stays within shadow DOM boundary
}));

// Parent: listen
<c-child onrecordsaved={handleRecordSaved}></c-child>
handleRecordSaved(event) {
    const { recordId } = event.detail;
}
```

## Security
- Never use `innerHTML` — it's an XSS vector. Use `lwc:dom="manual"` only with fully sanitized strings
- Apex calls made with user's sharing context automatically (unless Apex is `without sharing`)
- Avoid `eval()` and `new Function()`
- Don't store tokens in localStorage/sessionStorage in LWC

## Error Handling Pattern
```javascript
@track error;
@track errorMessage;

handleError(error) {
    this.error = error;
    this.errorMessage = (error.body ? error.body.message : error.message) || 'Unknown error';
}
```

```html
<template if:true={error}>
    <div class="slds-notify slds-notify_alert slds-theme_error">
        {errorMessage}
    </div>
</template>
```

## Performance
- Use `@wire` with reactive properties (`$propertyName`) for automatic re-fetch
- `connectedCallback` for one-time setup, not for recurring data loads
- Use `disconnectedCallback` to clean up timers/subscriptions
- Avoid deeply nested template conditionals — split into components

## Meta XML Targets
```xml
<targets>
    <target>lightning__RecordPage</target>
    <target>lightning__AppPage</target>
    <target>lightning__HomePage</target>
    <target>lightning__FlowScreen</target>
    <target>lightning__UtilityBar</target>
</targets>
```
