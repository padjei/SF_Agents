# Salesforce Metadata Patterns

## API Version
Always use `67.0` in all `-meta.xml` files for this project.

## Custom Object
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomObject xmlns="http://soap.sforce.com/2006/04/metadata">
    <deploymentStatus>Deployed</deploymentStatus>
    <description>Brief description of business purpose</description>
    <enableActivities>true</enableActivities>
    <enableHistory>true</enableHistory>
    <label>My Object</label>
    <nameField>
        <label>My Object Name</label>
        <type>Text</type>
    </nameField>
    <pluralLabel>My Objects</pluralLabel>
    <sharingModel>ReadWrite</sharingModel>
</CustomObject>
```

## Custom Field
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>MyField__c</fullName>
    <description>Field purpose</description>
    <externalId>false</externalId>
    <label>My Field</label>
    <length>255</length>
    <required>false</required>
    <type>Text</type>
    <unique>false</unique>
</CustomField>
```

## Permission Set
```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <description>Access for My Feature users</description>
    <hasActivationRequired>false</hasActivationRequired>
    <label>My Feature Access</label>
    <objectPermissions>
        <allowCreate>true</allowCreate>
        <allowDelete>false</allowDelete>
        <allowEdit>true</allowEdit>
        <allowRead>true</allowRead>
        <modifyAllRecords>false</modifyAllRecords>
        <object>MyObject__c</object>
        <viewAllRecords>false</viewAllRecords>
    </objectPermissions>
    <fieldPermissions>
        <editable>true</editable>
        <field>MyObject__c.MyField__c</field>
        <readable>true</readable>
    </fieldPermissions>
</PermissionSet>
```

## Validation Rule (object-level)
```xml
<validationRules>
    <fullName>MyField_Required_When_Active</fullName>
    <active>true</active>
    <description>MyField is required when Status is Active</description>
    <errorConditionFormula>AND(Status__c = 'Active', ISBLANK(MyField__c))</errorConditionFormula>
    <errorDisplayField>MyField__c</errorDisplayField>
    <errorMessage>MyField is required when the record is Active.</errorMessage>
</validationRules>
```

## Deployment Package (manifest/package.xml)
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Package xmlns="http://soap.sforce.com/2006/04/metadata">
    <types>
        <members>*</members>
        <name>ApexClass</name>
    </types>
    <types>
        <members>*</members>
        <name>LightningComponentBundle</name>
    </types>
    <version>67.0</version>
</Package>
```

## Common Metadata Types for Retrieval
```
ApexClass, ApexTrigger, ApexPage, ApexComponent
LightningComponentBundle, AuraDefinitionBundle
CustomObject, CustomField, CustomTab
Flow, FlowDefinition
PermissionSet, Profile
ValidationRule, WorkflowRule, WorkflowFieldUpdate
NamedCredential, ExternalService
ConnectedApp, RemoteSiteSetting
CustomMetadata, CustomSetting
Report, Dashboard
EmailTemplate
```
