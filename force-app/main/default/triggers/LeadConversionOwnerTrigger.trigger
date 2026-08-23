trigger LeadConversionOwnerTrigger on Lead (before update) {
    // Migration bypass: skip when the running user (migration runner) holds Bypass_Lead_Automation.
    if (FeatureManagement.checkPermission('Bypass_Lead_Automation')) return;
    LeadConversionOwnerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
}