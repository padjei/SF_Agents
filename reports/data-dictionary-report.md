# Report Spec: Data Dictionary

> **Purpose**: Complete field-level data dictionary for all custom objects and significantly customized standard objects.

## Output File

`reports/output/data-dictionary-{YYYYMMDD}.md`

---

## Required Sections

```markdown
# Salesforce Data Dictionary

**Org**: {org name}  
**Date**: {YYYY-MM-DD}  
**Author**: Claude Reverse Engineering Agent  
**Version**: 1.0  

---

## {ObjectLabel} ({ObjectAPIName__c})

**Description**: {Object description from metadata}  
**Record Count**: {from RecordCount SOQL}  
**Sharing Model**: {Private / Read / ReadWrite}  
**History Tracking**: {Yes / No}  
**Activities Enabled**: {Yes / No}  

| Field Label | API Name | Type | Length/Values | Required | Description | Notes |
|-------------|---------|------|--------------|---------|-------------|-------|
| Record ID | Id | ID | 18 | Yes | System generated unique identifier | Standard |
| Name | Name | Text | 80 | Yes | {Object} name | Standard |
| {Field Label} | {Field__c} | {Type} | {constraint} | {Yes/No} | {description} | {Custom/Standard} |

### Picklist Values for {PicklistField__c}
| Value | Label | Default | Active |
|-------|-------|---------|--------|

### Formula Fields
| Field | Formula | Purpose |
|-------|---------|---------|

### Roll-Up Summary Fields
| Field | Object | Aggregate | Criteria |
|-------|--------|-----------|---------|

---

## Relationships Map

| From Object | Relationship Name | To Object | Type | Required |
|-------------|------------------|-----------|------|---------|
| {ChildObject__c} | {RelationshipName} | {ParentObject__c} | Lookup / Master-Detail | |

---

## Validation Rules Reference

| Object | Rule Name | Condition | Error Message | Fields Affected |
|--------|-----------|-----------|--------------|----------------|

---

## Index & Performance Notes

| Object | Indexed Fields | External IDs | Notes |
|--------|---------------|-------------|-------|
```
