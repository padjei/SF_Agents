/**
 * Covers the SF Unification migration batches.
 *
 * Records are created on a LEGACY stage and migrated to Discovery, which is deliberate: Discovery is
 * the one target stage with no product, verification or Application gate in front of it, so the test
 * exercises the migration itself rather than the rest of the model's rules.
 *
 * The stage mapping is injected rather than read from custom metadata, so the test does not depend on
 * mapping records having been deployed.
 */
@IsTest
private class UnificationMigrationTest {

    private static final String LEGACY_STAGE = 'Needs Analysis';
    private static final String FUTURE_STAGE = 'Discovery';
    private static final String FUTURE_SUB   = 'Product Assessment';

    /** Mapping held in memory. Custom metadata cannot be inserted by a test. */
    private static void injectMapping(Boolean requiresApplication) {
        Opportunity_Stage_Mapping__mdt m = new Opportunity_Stage_Mapping__mdt(
            Legacy_Stage__c        = LEGACY_STAGE,
            Future_Stage__c        = FUTURE_STAGE,
            Future_Sub_Stage__c    = FUTURE_SUB,
            Requires_Application__c = requiresApplication,
            Active__c              = true
        );
        UnificationMigrationUtils.overrideStageMap(
            new Map<String, Opportunity_Stage_Mapping__mdt>{ LEGACY_STAGE.toLowerCase() => m }
        );
    }

    private static List<Opportunity> buildOpportunities(Integer howMany) {
        Account acct = new Account(Name = 'Migration Test Household');
        insert acct;

        // Type must equal the carrier's category, per Opp_Type_vs_Carrier_Ttype.
        Carrier__c carrier = new Carrier__c(Name = 'Migration Test Carrier', Category__c = 'ACA');
        insert carrier;

        List<Opportunity> opps = new List<Opportunity>();
        for (Integer i = 0; i < howMany; i++) {
            opps.add(new Opportunity(
                Name                    = 'Migration Test ' + i,
                AccountId               = acct.Id,
                StageName               = LEGACY_STAGE,
                CloseDate               = Date.today().addDays(30),
                Type                    = 'ACA',
                Opportunity_Sub_Type__c = 'ACA',
                Carrier_Lookup__c       = carrier.Id,
                Coverage_Year__c        = '2026'
            ));
        }
        insert opps;
        return opps;
    }

    @IsTest
    static void stageMigrationMapsAndPreservesTheOriginal() {
        List<Opportunity> opps = buildOpportunities(3);
        injectMapping(false);

        Test.startTest();
        Database.executeBatch(new OpportunityStageMigrationBatch('T-STAGE-01', new Set<String>{ '2026' }), 200);
        Test.stopTest();

        List<Opportunity> after = [
            SELECT StageName, Opportunity_Sub_Stage__c, Legacy_Stage__c, Migration_Batch_Id__c, Migration_Date_Time__c
            FROM Opportunity WHERE Id IN :opps
        ];
        System.assertEquals(3, after.size(), 'Expected all three test Opportunities back');
        for (Opportunity o : after) {
            System.assertEquals(FUTURE_STAGE, o.StageName, 'Stage should have been remapped');
            System.assertEquals(FUTURE_SUB, o.Opportunity_Sub_Stage__c, 'Sub-stage should have been set');
            System.assertEquals(LEGACY_STAGE, o.Legacy_Stage__c, 'The original stage must be preserved for rollback');
            System.assertEquals('T-STAGE-01', o.Migration_Batch_Id__c, 'The run must stamp its batch id');
            System.assertNotEquals(null, o.Migration_Date_Time__c, 'The run must stamp when it ran');
        }
    }

    @IsTest
    static void unmappedStageIsLeftAlone() {
        List<Opportunity> opps = buildOpportunities(1);
        // A mapping that does not match the record's stage.
        UnificationMigrationUtils.overrideStageMap(
            new Map<String, Opportunity_Stage_Mapping__mdt>{
                'negotiation' => new Opportunity_Stage_Mapping__mdt(
                    Legacy_Stage__c = 'Negotiation', Future_Stage__c = 'Quoted', Active__c = true)
            }
        );

        Test.startTest();
        Database.executeBatch(new OpportunityStageMigrationBatch('T-STAGE-02', null), 200);
        Test.stopTest();

        Opportunity after = [SELECT StageName, Migration_Batch_Id__c FROM Opportunity WHERE Id = :opps[0].Id];
        System.assertEquals(LEGACY_STAGE, after.StageName, 'An unmapped stage must not be changed');
        System.assertEquals(null, after.Migration_Batch_Id__c, 'An untouched row must keep a null marker so a re-run finds it');
    }

    @IsTest
    static void mappingRequiringAnApplicationSkipsWhenThereIsNone() {
        List<Opportunity> opps = buildOpportunities(1);
        injectMapping(true);

        Test.startTest();
        Database.executeBatch(new OpportunityStageMigrationBatch('T-STAGE-03', null), 200);
        Test.stopTest();

        Opportunity after = [SELECT StageName, Migration_Batch_Id__c FROM Opportunity WHERE Id = :opps[0].Id];
        System.assertEquals(LEGACY_STAGE, after.StageName,
            'A mapping that demands an Application must not fire without one');
        System.assertEquals(null, after.Migration_Batch_Id__c, 'Skipped rows stay eligible for a later run');
    }

    @IsTest
    static void rollbackRestoresTheOriginalStage() {
        List<Opportunity> opps = buildOpportunities(2);

        // Stand the records in the state a completed phase 08 would leave them: on the future stage,
        // original preserved, marker stamped. Rollback is tested in isolation because a test may only
        // bracket one batch with startTest/stopTest, and async work queued after stopTest never runs.
        List<Opportunity> migrated = new List<Opportunity>();
        for (Opportunity o : opps) {
            migrated.add(new Opportunity(
                Id                      = o.Id,
                StageName               = FUTURE_STAGE,
                Opportunity_Sub_Stage__c = FUTURE_SUB,
                Legacy_Stage__c         = LEGACY_STAGE,
                Migration_Batch_Id__c   = 'T-ROLL-01',
                Migration_Date_Time__c  = System.now()
            ));
        }
        update migrated;

        Test.startTest();
        Database.executeBatch(
            new UnificationMigrationRollbackBatch('T-ROLL-01', UnificationMigrationRollbackBatch.RollbackMode.REVERT_STAGE),
            200
        );
        Test.stopTest();

        List<Opportunity> after = [
            SELECT StageName, Migration_Batch_Id__c FROM Opportunity WHERE Id IN :opps
        ];
        for (Opportunity o : after) {
            System.assertEquals(LEGACY_STAGE, o.StageName, 'Rollback must put the original stage back');
            System.assertEquals(null, o.Migration_Batch_Id__c, 'Rollback must release the marker');
        }
    }

    @IsTest
    static void rollbackDeletesRecordsCreatedByARun() {
        List<Opportunity> opps = buildOpportunities(2);
        update new List<Opportunity>{
            new Opportunity(Id = opps[0].Id, Migration_Batch_Id__c = 'T-ROLL-02'),
            new Opportunity(Id = opps[1].Id, Migration_Batch_Id__c = 'T-ROLL-02')
        };

        Test.startTest();
        Database.executeBatch(
            new UnificationMigrationRollbackBatch(
                'T-ROLL-02', UnificationMigrationRollbackBatch.RollbackMode.DELETE_CREATED, 'Opportunity'),
            200
        );
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Opportunity WHERE Migration_Batch_Id__c = 'T-ROLL-02'],
            'DELETE_CREATED must remove every row the run created');
    }

    @IsTest
    static void rollbackRefusesToRunUnscoped() {
        Boolean threw = false;
        try {
            new UnificationMigrationRollbackBatch('', UnificationMigrationRollbackBatch.RollbackMode.REVERT_STAGE);
        } catch (UnificationMigrationRollbackBatch.RollbackException e) {
            threw = true;
        }
        System.assert(threw, 'Rollback without a batch id would be unbounded and must be refused');
    }

    @IsTest
    static void stageMigrationRefusesWithoutABatchId() {
        Boolean threw = false;
        try {
            new OpportunityStageMigrationBatch(null, null);
        } catch (OpportunityStageMigrationBatch.MigrationException e) {
            threw = true;
        }
        System.assert(threw, 'Without a batch id there is no handle for reconciliation or rollback');
    }

    @IsTest
    static void utilityHelpersBehave() {
        System.assertEquals(3, UnificationMigrationUtils.parseYears('2025, 2026 ,2027').size(),
            'Years should parse and trim');
        System.assertEquals(0, UnificationMigrationUtils.parseYears(null).size(),
            'A null scope means all years, not a broken set');

        Opportunity o = new Opportunity();
        UnificationMigrationUtils.stamp(o, 'T-UTIL', System.now());
        System.assertEquals('T-UTIL', o.Migration_Batch_Id__c, 'stamp must set the batch id');
        System.assertNotEquals(null, o.Migration_Date_Time__c, 'stamp must set the run time');

        UnificationMigrationUtils.Summary s = new UnificationMigrationUtils.Summary('Phase X', 'T-UTIL');
        s.recordError(null, 'first problem');
        s.recordError(null, 'first problem');
        System.assertEquals(2, s.failed, 'Every failure counts');
        System.assertEquals(1, s.errorSamples.size(), 'Identical errors are only sampled once');
        System.assert(s.render().contains('T-UTIL'), 'The report must name the run');

        UnificationMigrationUtils.report(s); // send is skipped under test; the message is still built

        Messaging.SingleEmailMessage mail = UnificationMigrationUtils.buildReportEmail(s);
        System.assert(mail.getSubject().contains('T-UTIL'), 'The subject must name the run');
        System.assert(mail.getSubject().contains('2 failed'), 'The subject must lead with the failure count');
        System.assert(mail.getPlainTextBody().contains('Phase X'), 'The body must name the phase');
    }

    @IsTest
    static void stageMapReadsFromMetadataWhenNotInjected() {
        // Clear any injected map so the real custom metadata query runs. The org may hold no mapping
        // records yet, which is fine - this covers the load path and proves it degrades to empty
        // rather than throwing.
        UnificationMigrationUtils.overrideStageMap(null);
        Map<String, Opportunity_Stage_Mapping__mdt> loaded = UnificationMigrationUtils.getStageMap();
        System.assertNotEquals(null, loaded, 'The loader must return a map, never null');

        // Second call must come from cache rather than re-querying.
        System.assertEquals(loaded.size(), UnificationMigrationUtils.getStageMap().size(),
            'Repeat calls must be served from the cache');
    }

    @IsTest
    static void tallyCountsSuccessesAndFailuresTogether() {
        List<Account> seeded = new List<Account>{
            new Account(Name = 'Tally Test A'),
            new Account(Name = 'Tally Test B')
        };
        insert seeded;

        // Two distinct rows - one valid, one that fails on a missing required field.
        // They must be different records: a single DML list cannot carry the same Id twice.
        List<Account> rows = new List<Account>{
            new Account(Id = seeded[0].Id, Name = 'Tally Test Renamed'),
            new Account(Id = seeded[1].Id, Name = null)
        };
        Database.SaveResult[] results = Database.update(rows, false);

        UnificationMigrationUtils.Summary s = new UnificationMigrationUtils.Summary('Phase Tally', 'T-TALLY');
        UnificationMigrationUtils.tally(results, rows, s);
        System.assertEquals(1, s.succeeded, 'The valid row should be counted as a success');
        System.assertEquals(1, s.failed, 'The invalid row should be counted as a failure');
        System.assertEquals(1, s.errorSamples.size(), 'The failure should be sampled');
    }
}
