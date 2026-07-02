# Apex Best Practices

## Lessons Learned from Live Org Analysis (2026-06-24)

### Critical: Always Declare Sharing on @AuraEnabled Controllers
Real org finding: `CreateContractController` and `UpdateContractController` both omitted the sharing keyword.
Result: Runs in system context — all record queries bypass org sharing model.
**Rule**: Every Apex class with `@AuraEnabled` methods MUST declare `with sharing`.

### Critical: Named Credential Endpoints Must Be Configured Before Deploy
Real org finding: 4 Named Credentials with null endpoints deployed to org.
Result: DFOApexMockService, DeliveryTrackingService, LogisticsSystemAdapter ALL broken at runtime.
**Rule**: Validate Named Credential endpoints via Setup → Named Credentials before deploying callers.

### Critical: Never Hardcode Business Data Values in DML
Real org finding: `LogisticsSystemAdapter.saveTrackingReference()` writes hardcoded tracking reference to every OrderItem.
Result: Every order gets same fake tracking number regardless of actual logistics response.
**Rule**: Extract dynamic values from API responses; never hardcode business data values.

### High: IntegrationCalloutResponse Success/Error State Must Be Consistent
Real org finding: `DFOApexMockService` creates `new IntegrationCalloutResponse(true)` then sets error code 500.
Result: Revenue Cloud cannot determine whether the call succeeded or failed.
**Rule**: If response code >= 400, pass `false` to `IntegrationCalloutResponse()`.

---

## Security
- Always declare `with sharing` or explicitly `without sharing` — never implicit
- Never use `String.escapeSingleQuotes()` as the only SOQL injection defense — use bind variables
- Check CRUD permissions: `Schema.sObjectType.Account.isCreateable()`
- Check FLS: `Schema.sObjectType.Account.fields.Name.isAccessible()`
- Use `Security.stripInaccessible()` for bulk FLS enforcement

## Bulkification
- All code must handle 200 records (trigger batch size)
- Never SOQL/DML inside for-loops — collect IDs, then query/DML once
- Use Maps for lookup by ID: `Map<Id, SObject>`
- Use `Database.insert(list, false)` for partial success with error handling

## Governor Limits Quick Reference
| Resource | Limit |
|----------|-------|
| SOQL queries | 100 (sync), 200 (async) |
| SOQL rows returned | 50,000 |
| DML statements | 150 |
| DML rows | 10,000 |
| Heap size | 6MB sync, 12MB async |
| CPU time | 10,000ms sync, 60,000ms async |
| Callouts | 100 |

## Industries Integration Framework Pattern (ProcessIntegrationProviderAdvanced)
```apex
global with sharing class MyAdapter implements industriesintegrationfwk.ProcessIntegrationProviderAdvanced {
    
    global static industriesintegrationfwk.IntegrationCalloutResponse executeCallout(
        String requestGuid, String inputRecordId, String payload,
        Map<String, Object> attributes, industriesintegrationfwk.HttpBaseProvider httpProvider) {
        try {
            HttpResponse response = makeCallout(httpProvider, payload);
            Boolean isSuccess = response.getStatusCode() >= 200 && response.getStatusCode() < 300;
            industriesintegrationfwk.IntegrationCalloutResponse resp =
                new industriesintegrationfwk.IntegrationCalloutResponse(isSuccess);
            resp.setResponseCode(response.getStatusCode());
            if (!isSuccess) resp.setErrorMessage('Integration failed: ' + response.getStatus());
            return resp;
        } catch (Exception e) {
            industriesintegrationfwk.IntegrationCalloutResponse resp =
                new industriesintegrationfwk.IntegrationCalloutResponse(false);
            resp.setResponseCode(500);
            resp.setErrorMessage(e.getMessage());
            return resp;
        }
    }
    
    global static List<industriesintegrationfwk.ApexProviderAttr> getProviderAttributes() {
        return new List<industriesintegrationfwk.ApexProviderAttr>{
            new industriesintegrationfwk.ApexProviderAttr('Named Credential', 'Named_Credential', 'MyNC', true, 'String'),
            new industriesintegrationfwk.ApexProviderAttr('Timeout (ms)', 'TimeoutMs', '10000', true, 'Integer')
        };
    }
}
```

## Error Handling
```apex
try {
    Database.SaveResult[] results = Database.insert(records, false);
    for (Database.SaveResult r : results) {
        if (!r.isSuccess()) {
            for (Database.Error err : r.getErrors()) {
                // log error — never swallow
            }
        }
    }
} catch (DmlException e) {
    throw new MyCustomException('DML failed: ' + e.getMessage());
}
```

## Test Isolation
- `@isTest(seeAllData=false)` always
- Use `@TestSetup` for shared data
- Assert with meaningful messages: `System.assertEquals(expected, actual, 'message')`
- Use `Test.startTest()`/`Test.stopTest()` for async and fresh governor limits
- Use `HttpCalloutMock` for ALL callout code — never skip callout execution paths in tests
