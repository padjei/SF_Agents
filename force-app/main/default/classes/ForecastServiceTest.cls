@isTest
private class ForecastServiceTest {

    @TestSetup
    static void setup() {
        Account acc = TestDataFactory.createAccount('Forecast Test Account', true);

        // Create opportunities spread across current and next month
        Date thisMonthClose = Date.newInstance(System.today().year(), System.today().month(), 15);
        Date nextMonthClose = thisMonthClose.addMonths(1);

        List<Opportunity> opps = new List<Opportunity>{
            new Opportunity(Name='Opp Prospecting', AccountId=acc.Id, StageName='Prospecting', CloseDate=thisMonthClose, Amount=10000),
            new Opportunity(Name='Opp Closed Won', AccountId=acc.Id, StageName='Closed Won', CloseDate=thisMonthClose, Amount=25000),
            new Opportunity(Name='Opp Closed Lost', AccountId=acc.Id, StageName='Closed Lost', CloseDate=thisMonthClose, Amount=5000),
            new Opportunity(Name='Opp Next Month', AccountId=acc.Id, StageName='Prospecting', CloseDate=nextMonthClose, Amount=8000)
        };
        insert opps;
    }

    @isTest
    static void testGetFilterOptions_ReturnsOwnersAndStages() {
        Test.startTest();
        Map<String, Object> result = ForecastService.getFilterOptions();
        Test.stopTest();

        System.assertNotEquals(null, result, 'getFilterOptions should return a non-null map');
        System.assert(result.containsKey('owners'), 'Result must contain owners key');
        System.assert(result.containsKey('stages'), 'Result must contain stages key');

        List<Object> owners = (List<Object>) result.get('owners');
        System.assert(owners.size() > 0, 'At least one active user should be returned');

        List<Object> stages = (List<Object>) result.get('stages');
        System.assert(stages.size() > 0, 'At least one opportunity stage should be returned');
    }

    @isTest
    static void testGetForecast_NoFilters_ReturnsRows() {
        Test.startTest();
        ForecastService.ForecastResponse resp = ForecastService.getForecast(null, null, 6);
        Test.stopTest();

        System.assertNotEquals(null, resp, 'ForecastResponse should not be null');
        System.assertEquals(6, resp.rows.size(), 'Should return exactly 6 month rows');
        System.assertNotEquals(null, resp.totalForecast, 'totalForecast must not be null');
        System.assertNotEquals(null, resp.pipelineCoverage, 'pipelineCoverage must not be null');
        System.assertNotEquals(null, resp.winRateTrend, 'winRateTrend must not be null');
    }

    @isTest
    static void testGetForecast_HorizonClamped_DefaultsToSix() {
        Test.startTest();
        ForecastService.ForecastResponse zeroHorizon = ForecastService.getForecast(null, null, 0);
        ForecastService.ForecastResponse negativeHorizon = ForecastService.getForecast(null, null, -5);
        ForecastService.ForecastResponse tooLargeHorizon = ForecastService.getForecast(null, null, 25);
        Test.stopTest();

        System.assertEquals(6, zeroHorizon.rows.size(), 'Zero horizon should default to 6');
        System.assertEquals(6, negativeHorizon.rows.size(), 'Negative horizon should default to 6');
        System.assertEquals(6, tooLargeHorizon.rows.size(), 'Horizon > 24 should default to 6');
    }

    @isTest
    static void testGetForecast_ByStage_FiltersCorrectly() {
        Test.startTest();
        ForecastService.ForecastResponse resp = ForecastService.getForecast(null, 'Closed Won', 6);
        Test.stopTest();

        System.assertNotEquals(null, resp, 'ForecastResponse should not be null');
        // winRateTrend = 100% because only Closed Won opps match
        System.assertEquals(100.0, resp.winRateTrend, 'Win rate should be 100 when filtering to Closed Won only');
    }

    @isTest
    static void testGetForecast_ByOwner_FiltersToUser() {
        User runningUser = [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];

        Test.startTest();
        ForecastService.ForecastResponse resp = ForecastService.getForecast(runningUser.Id, null, 3);
        Test.stopTest();

        System.assertNotEquals(null, resp, 'ForecastResponse should not be null');
        System.assertEquals(3, resp.rows.size(), 'Horizon=3 should yield 3 month rows');
    }

    @isTest
    static void testGetForecast_EmptyStageString_TreatedAsNoFilter() {
        Test.startTest();
        ForecastService.ForecastResponse resp = ForecastService.getForecast(null, '   ', 6);
        Test.stopTest();

        System.assertNotEquals(null, resp, 'ForecastResponse should not be null with blank stage');
    }

    @isTest
    static void testGetForecast_Bulk_200Opps() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Forecast Test Account' LIMIT 1];
        Date closeDate = Date.newInstance(System.today().year(), System.today().month(), 20);

        List<Opportunity> opps = new List<Opportunity>();
        for (Integer i = 0; i < 200; i++) {
            opps.add(new Opportunity(
                Name = 'Bulk Opp ' + i,
                AccountId = acc.Id,
                StageName = 'Prospecting',
                CloseDate = closeDate,
                Amount = 500
            ));
        }
        insert opps;

        Long startTime = System.currentTimeMillis();
        Test.startTest();
        ForecastService.ForecastResponse resp = ForecastService.getForecast(null, null, 6);
        Test.stopTest();
        Long duration = System.currentTimeMillis() - startTime;

        System.assertNotEquals(null, resp, 'Should handle 200+ opportunities');
        System.assert(duration < 10000, 'Forecast with 200 records exceeded 10s — potential performance regression. Duration: ' + duration + 'ms');
    }

    @isTest
    static void testForecastRow_DefaultValues() {
        ForecastService.ForecastRow row = new ForecastService.ForecastRow('2025-01', 'January 2025');
        System.assertEquals('2025-01', row.monthKey);
        System.assertEquals('January 2025', row.monthLabel);
        System.assertEquals(0, row.weightedAmount);
        System.assertEquals(0, row.bestCase);
        System.assertEquals(0, row.commitAmount);
        System.assertEquals(0, row.closedWon);
    }
}