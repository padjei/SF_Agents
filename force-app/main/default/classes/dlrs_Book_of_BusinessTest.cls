/**
 * Auto Generated and Deployed by the Declarative Lookup Rollup Summaries Tool package (dlrs)
 **/
@IsTest
private class dlrs_Book_of_BusinessTest
{
    @IsTest
    private static void testTrigger()
    {
        // Force the dlrs_Book_of_BusinessTrigger to be invoked, fails the test if org config or other Apex code prevents this.
        dlrs.RollupService.testHandler(new Book_of_Business__c());
    }
}
