# SOQL Optimization Rules

## Index Usage
- Filter on indexed fields first: `Id`, `Name`, `CreatedDate`, `SystemModstamp`, external IDs, unique fields, custom indexed fields
- Avoid leading wildcards: `LIKE '%value'` cannot use an index
- Trailing wildcards are fine: `LIKE 'value%'`
- `!=` and `NOT IN` prevent index use

## Selective Queries (Large Objects)
For objects with >200K records, queries must be selective:
- Filter must match <10% of records OR <333,000 records (whichever is less)
- Combine indexed field filters with AND to increase selectivity
- Use `LIMIT` clauses when full results aren't needed

## Relationship Queries
```soql
-- Good: parent-to-child subquery (1 query)
SELECT Id, Name, (SELECT Id, Amount FROM Opportunities) FROM Account WHERE ...

-- Bad: separate queries in a loop (N+1 problem)
for (Account a : accounts) {
    List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE AccountId = :a.Id];
}
```

## Aggregates
```soql
-- Use aggregate queries instead of loading all records for counting
SELECT COUNT(Id), StageName FROM Opportunity WHERE CloseDate = THIS_YEAR GROUP BY StageName

-- Avoid: loading 50K records just to count them
List<Opportunity> opps = [SELECT Id FROM Opportunity]; // Don't do this for counts
Integer count = opps.size();
```

## SOQL in Apex Patterns

### Good Pattern
```apex
// Collect IDs first
Set<Id> accountIds = new Set<Id>();
for (Opportunity opp : triggerNew) {
    accountIds.add(opp.AccountId);
}
// Single query outside loop
Map<Id, Account> accounts = new Map<Id, Account>(
    [SELECT Id, Name FROM Account WHERE Id IN :accountIds]
);
```

### Bad Pattern
```apex
for (Opportunity opp : triggerNew) {
    Account acc = [SELECT Id FROM Account WHERE Id = :opp.AccountId]; // SOQL in loop!
}
```

## Query Plan Tool
Use Developer Console Query Plan or REST API `explain` to check query performance:
```
/services/data/v67.0/query?explain=SELECT+Id+FROM+Account+WHERE+Name='Test'
```

A good plan has `TableScan: false` and high `relativeCost` ratio.
