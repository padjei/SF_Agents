public with sharing class ForecastService {
    public class ForecastRow {
        @AuraEnabled public String monthKey;
        @AuraEnabled public String monthLabel;
        @AuraEnabled public Decimal weightedAmount;
        @AuraEnabled public Decimal bestCase;
        @AuraEnabled public Decimal commitAmount;
        @AuraEnabled public Decimal closedWon;

        public ForecastRow(String key, String label) {
            monthKey = key;
            monthLabel = label;
            weightedAmount = 0;
            bestCase = 0;
            commitAmount = 0;
            closedWon = 0;
        }
    }

    public class ForecastResponse {
        @AuraEnabled public List<ForecastRow> rows;
        @AuraEnabled public Decimal totalForecast;
        @AuraEnabled public Decimal pipelineCoverage;
        @AuraEnabled public Decimal winRateTrend;
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getFilterOptions() {
        // Owners (active users with at least view rights on Opportunity)
        List<User> users = [
            SELECT Id, Name
            FROM User
            WHERE IsActive = true
            ORDER BY Name
            LIMIT 500
        ];
        List<Map<String, String>> owners = new List<Map<String, String>>();
        for (User u : users) {
            owners.add(new Map<String, String>{ 'label' => u.Name, 'value' => u.Id });
        }

        // Distinct stages from OpportunityStage
        List<OpportunityStage> stages = [
            SELECT MasterLabel
            FROM OpportunityStage
            ORDER BY SortOrder ASC
        ];
        List<Map<String, String>> stageOptions = new List<Map<String, String>>();
        for (OpportunityStage s : stages) {
            stageOptions.add(new Map<String, String>{ 'label' => s.MasterLabel, 'value' => s.MasterLabel });
        }

        return new Map<String, Object>{
            'owners' => owners,
            'stages' => stageOptions
        };
    }

    @AuraEnabled(cacheable=true)
    public static ForecastResponse getForecast(Id ownerId, String stageName, Integer horizon) {
        Integer months = (horizon == null || horizon <= 0 || horizon > 24) ? 6 : horizon;

        // Build month buckets starting current month
        Date startMonth = Date.newInstance(System.today().year(), System.today().month(), 1);
        Map<String, ForecastRow> buckets = new Map<String, ForecastRow>();
        List<ForecastRow> ordered = new List<ForecastRow>();
        for (Integer i = 0; i < months; i++) {
            Date m = startMonth.addMonths(i);
            String monthStr = String.valueOf(m.month());
            if (monthStr.length() == 1) monthStr = '0' + monthStr;
            String key = String.valueOf(m.year()) + '-' + monthStr;
            String label = m.toStartOfMonth().format();
            ForecastRow row = new ForecastRow(key, label);
            buckets.put(key, row);
            ordered.add(row);
        }

        // Stage probabilities map
        Map<String, Decimal> probByStage = new Map<String, Decimal>();
        for (OpportunityStage st : [SELECT MasterLabel, DefaultProbability, IsClosed, IsWon FROM OpportunityStage]) {
            Decimal p = st.DefaultProbability == null ? 0 : (Decimal.valueOf((Integer)st.DefaultProbability) / 100);
            probByStage.put(st.MasterLabel, p);
        }

        // Precompute end boundary — dynamic SOQL bind variables cannot call methods
        Date endMonth = startMonth.addMonths(months);

        // Query opportunities in window
        String soql = 'SELECT Amount, CloseDate, StageName, IsClosed, IsWon, OwnerId FROM Opportunity ' +
                      'WHERE IsDeleted = false ' +
                      'AND CloseDate >= :startMonth ' +
                      'AND CloseDate < :endMonth';

        if (ownerId != null) {
            soql += ' AND OwnerId = :ownerId';
        }
        if (stageName != null && stageName.trim().length() > 0) {
            soql += ' AND StageName = :stageName';
        }

        List<Opportunity> opps = Database.query(soql);

        // Compute aggregates
        Decimal totalWeighted = 0;
        Decimal totalOpenAmount = 0;
        Decimal totalClosedWon = 0;
        Integer wonCount = 0;
        Integer closedCount = 0;

        for (Opportunity o : opps) {
            Date m = Date.newInstance(o.CloseDate.year(), o.CloseDate.month(), 1);
            String monthStr2 = String.valueOf(m.month());
            if (monthStr2.length() == 1) monthStr2 = '0' + monthStr2;
            String key = String.valueOf(m.year()) + '-' + monthStr2;
            ForecastRow row = buckets.get(key);
            if (row == null) continue;

            Decimal amount = o.Amount == null ? 0 : o.Amount;

            // Weighted by stage probability
            Decimal p = probByStage.containsKey(o.StageName) ? probByStage.get(o.StageName) : 0;
            Decimal weighted = amount * p;

            row.weightedAmount += weighted;

            // Best case = weighted + stretch factor for open deals (simple heuristic 1.1x)
            if (!o.IsClosed) {
                row.bestCase += (weighted * 1.1);
                totalOpenAmount += amount;
            }

            // Commit = conservative: 0.7x of weighted for open deals + all closed won
            if (o.IsClosed && o.IsWon) {
                row.commitAmount += amount;
                row.closedWon += amount;
                totalClosedWon += amount;
                wonCount++;
                closedCount++;
            } else if (o.IsClosed && !o.IsWon) {
                closedCount++;
            } else {
                row.commitAmount += (weighted * 0.7);
            }

            totalWeighted += weighted;
        }

        ForecastResponse resp = new ForecastResponse();
        resp.rows = ordered;
        resp.totalForecast = totalWeighted.setScale(2);
        // Pipeline coverage heuristic: (Open pipeline + won) / totalForecast, guard divide-by-zero
        resp.pipelineCoverage = (resp.totalForecast == 0) ? 0 : ((totalOpenAmount + totalClosedWon) / resp.totalForecast).setScale(2);
        // Win rate trend proxied by won/closed in the queried window
        resp.winRateTrend = (closedCount == 0) ? 0 : (Decimal.valueOf(wonCount) / Decimal.valueOf(closedCount) * 100).setScale(1);

        return resp;
    }
}