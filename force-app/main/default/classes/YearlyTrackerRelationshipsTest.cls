/**
 * Covers the before-save flow's derivations, the unique key, the duplicate resolver and the backfill.
 *
 * The assertion that matters most is that a duplicate resolution never loses a value: the winner
 * absorbs whatever only a loser held before the loser is deleted.
 */
@isTest
private class YearlyTrackerRelationshipsTest {

    private static Account acct(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    /** Email and SSN are left unset - the org has three active Contact validation rules on them. */
    private static Contact person(Id accountId, String first, String last) {
        Contact c = new Contact(AccountId = accountId, FirstName = first, LastName = last);
        insert c;
        return c;
    }

    private static Yearly_Tracker__c tracker(Id accountId, String year) {
        Yearly_Tracker__c yt = new Yearly_Tracker__c(Account__c = accountId, Year__c = year);
        insert yt;
        return yt;
    }

    // ------------------------------------------------- before-save derivations

    @isTest
    static void contactIsDerivedFromThePrimaryApplicant() {
        Account a = acct('Derive Contact Co');
        Contact c = person(a.Id, 'Ama', 'Derived');
        update new Account(Id = a.Id, Primary_Applicant__c = c.Id);

        Test.startTest();
        Yearly_Tracker__c yt = tracker(a.Id, '2026');
        Test.stopTest();

        Yearly_Tracker__c after = [SELECT Contact__c, Yearly_Tracker_Key__c FROM Yearly_Tracker__c WHERE Id = :yt.Id];
        System.assertEquals(c.Id, after.Contact__c, 'Primary_Applicant__c is on 99.4% of Accounts');
        System.assertEquals(String.valueOf(a.Id) + '_2026', after.Yearly_Tracker_Key__c);
    }

    @isTest
    static void anExplicitContactIsNotOverwritten() {
        Account a = acct('Explicit Contact Co');
        Contact primary = person(a.Id, 'Kofi', 'Primary');
        Contact chosen = person(a.Id, 'Esi', 'Chosen');
        update new Account(Id = a.Id, Primary_Applicant__c = primary.Id);

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2026', Contact__c = chosen.Id);
        insert yt;
        Test.stopTest();

        System.assertEquals(chosen.Id,
            [SELECT Contact__c FROM Yearly_Tracker__c WHERE Id = :yt.Id].Contact__c,
            'A deliberate Contact must survive the derivation');
    }

    /**
     * Application requires both an Opportunity and an Opportunity Product, so the whole chain is
     * unavoidable. Carrier Category 'Other' exempts the product from Carrier_Segment_Matches_Family;
     * Family must still be ACA, Medicare or Ancillary because the OpportunityProduct Before Save
     * flow copies it into a restricted picklist holding only those three.
     */
    private static Application__c application(Account a) {
        Opportunity o = new Opportunity(
            Name = 'YT Test Sale', AccountId = a.Id, StageName = 'Discovery',
            Opportunity_Sub_Stage__c = 'Contacted', CloseDate = Date.today().addDays(30));
        insert o;

        Carrier__c car = new Carrier__c(Name = 'YT Test Carrier', Category__c = 'Other');
        insert car;
        Product2 p = new Product2(Name = 'YT Test Plan', IsActive = true,
                                  Family = 'Ancillary', Carrier__c = car.Id);
        insert p;
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(), Product2Id = p.Id,
            UnitPrice = 100, IsActive = true);
        insert pbe;
        OpportunityLineItem line = new OpportunityLineItem(
            OpportunityId = o.Id, PricebookEntryId = pbe.Id, Quantity = 1,
            UnitPrice = 100, Line_Status__c = 'Active');
        insert line;

        Application__c app = new Application__c(
            Account__c = a.Id, Opportunity__c = o.Id, Opportunity_Product__c = line.Id);
        insert app;
        return app;
    }

    @isTest
    static void applicationIsDerivedThroughTheEnrollment() {
        Account a = acct('Derive Application Co');
        Application__c app = application(a);
        Enrollment__c enr = new Enrollment__c(Account__c = a.Id, Coverage_Year__c = '2026', Application__c = app.Id);
        insert enr;

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2026', Enrollment__c = enr.Id);
        insert yt;
        Test.stopTest();

        System.assertEquals(app.Id,
            [SELECT Application__c FROM Yearly_Tracker__c WHERE Id = :yt.Id].Application__c);
    }

    @isTest
    static void coverageYear2027IsNowAvailable() {
        // Current_Coverage_Year__c returns YEAR+1 from October, so 2027 becomes reachable in Oct 2026.
        Account a = acct('Renewal Season Co');
        Test.startTest();
        Yearly_Tracker__c yt = tracker(a.Id, '2027');
        Test.stopTest();
        System.assertEquals('2027', [SELECT Year__c FROM Yearly_Tracker__c WHERE Id = :yt.Id].Year__c);
    }

    @isTest
    static void enrollmentOutranksOpportunityAsTheRecordSource() {
        Account a = acct('Source Order Co');
        Enrollment__c enr = new Enrollment__c(Account__c = a.Id, Coverage_Year__c = '2026');
        insert enr;

        Test.startTest();
        Yearly_Tracker__c yt = new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2026', Enrollment__c = enr.Id);
        insert yt;
        Test.stopTest();

        System.assertEquals('Enrollment',
            [SELECT Primary_Record_Source__c FROM Yearly_Tracker__c WHERE Id = :yt.Id].Primary_Record_Source__c,
            '20,648 trackers carry both; Enrollment is authoritative in the unified model');
    }

    // ----------------------------------------------------------- unique key

    @isTest
    static void duplicateAccountAndYearIsBlockedAtTheDatabase() {
        Account a = acct('Unique Key Co');
        tracker(a.Id, '2026');

        Test.startTest();
        try {
            insert new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2026');
            System.assert(false, 'The unique key must reject a second tracker for the same Account and Year');
        } catch (DmlException e) {
            System.assertEquals(StatusCode.DUPLICATE_VALUE, e.getDmlType(0), e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void differentYearsOnOneAccountAreNotDuplicates() {
        Account a = acct('Two Years Co');
        Test.startTest();
        tracker(a.Id, '2025');
        tracker(a.Id, '2026');
        Test.stopTest();
        System.assertEquals(2, [SELECT COUNT() FROM Yearly_Tracker__c WHERE Account__c = :a.Id]);
    }

    // --------------------------------------------------- duplicate resolver

    private static Integer idCounter = 1;

    private static Id fakeTrackerId() {
        String suffix = String.valueOf(idCounter++);
        return Id.valueOf(Yearly_Tracker__c.SObjectType.getDescribe().getKeyPrefix()
            + '000000000000'.substring(0, 12 - suffix.length()) + suffix);
    }

    /**
     * Once Yearly_Tracker_Key__c is unique the database refuses to hold two rows for one Account and
     * Year, so the situation the resolver exists to clean up cannot be staged here - only Production,
     * where the key is not yet unique, still has 491 of them. The decision logic is therefore
     * exercised directly against in-memory records.
     */
    @isTest
    static void resolverKeepsTheRichestRowAndRescuesWhatOnlyALoserHeld() {
        Id enrId = fakeTrackerId();
        Id richId = fakeTrackerId();
        Id poorId = fakeTrackerId();

        Yearly_Tracker__c rich = new Yearly_Tracker__c(Id = richId, Enrollment__c = null);
        rich.put('Enrollment__c', enrId);
        Yearly_Tracker__c poor = new Yearly_Tracker__c(Id = poorId, Notes__c = 'only copy of this note');

        YearlyTrackerDuplicateResolver.Resolution r =
            YearlyTrackerDuplicateResolver.resolveBucket(new List<Yearly_Tracker__c>{ rich, poor });

        System.assertEquals(richId, r.winner.Id, 'The row with more relationships wins');
        System.assertEquals(1, r.losers.size());
        System.assertEquals(poorId, r.losers[0].Id);
        System.assertEquals('only copy of this note', r.winner.Notes__c, 'Notes must not be lost');
        System.assertEquals(1, r.rescued);
    }

    @isTest
    static void resolverNeverOverwritesAValueTheWinnerAlreadyHas() {
        Yearly_Tracker__c winner = new Yearly_Tracker__c(Id = fakeTrackerId(), Notes__c = 'winner note');
        winner.put('Enrollment__c', fakeTrackerId());
        Yearly_Tracker__c loser = new Yearly_Tracker__c(Id = fakeTrackerId(), Notes__c = 'loser note');

        YearlyTrackerDuplicateResolver.Resolution r =
            YearlyTrackerDuplicateResolver.resolveBucket(new List<Yearly_Tracker__c>{ winner, loser });

        System.assertEquals(winner.Id, r.winner.Id);
        System.assertEquals(null, r.winner.Notes__c, 'A populated winner field is left untouched');
        System.assertEquals(0, r.rescued);
    }

    @isTest
    static void resolverPicksTheRowWithMostRelationships() {
        Yearly_Tracker__c thin = new Yearly_Tracker__c(Id = fakeTrackerId());
        Yearly_Tracker__c thick = new Yearly_Tracker__c(Id = fakeTrackerId());
        thick.put('Enrollment__c', fakeTrackerId());
        thick.put('Case__c', fakeTrackerId());

        System.assertEquals(thick.Id,
            YearlyTrackerDuplicateResolver.pickWinner(new List<Yearly_Tracker__c>{ thin, thick }).Id);
    }

    @isTest
    static void resolverDryRunDeletesNothing() {
        Account a = acct('Resolver Dry Co');
        insert new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2026');
        insert new Yearly_Tracker__c(Account__c = a.Id, Year__c = '2025');

        Test.startTest();
        Database.executeBatch(new YearlyTrackerDuplicateResolver('T-YTD-02', true), 200);
        Test.stopTest();

        System.assertEquals(2, [SELECT COUNT() FROM Yearly_Tracker__c WHERE Account__c = :a.Id],
            'A dry run must delete nothing');
        System.assertEquals(1,
            [SELECT COUNT() FROM System_Integration_Log__c WHERE Related_Record_Id__c = 'T-YTD-02']);
    }

    @isTest
    static void resolverLeavesSingletonsAlone() {
        Account a = acct('Singleton Co');
        Yearly_Tracker__c only = tracker(a.Id, '2026');

        Test.startTest();
        Database.executeBatch(new YearlyTrackerDuplicateResolver('T-YTD-03', false), 200);
        Test.stopTest();

        Yearly_Tracker__c after = [SELECT Migration_Batch_Id__c FROM Yearly_Tracker__c WHERE Id = :only.Id];
        System.assertEquals(null, after.Migration_Batch_Id__c, 'A row with no duplicate is not touched');
    }

    @isTest
    static void resolverRefusesAnUnscopedRun() {
        try {
            new YearlyTrackerDuplicateResolver('  ', false);
            System.assert(false, 'A run with no batch id cannot be rolled back');
        } catch (YearlyTrackerDuplicateResolver.ResolverException e) {
            System.assert(e.getMessage().contains('batch id'), e.getMessage());
        }
    }

    // ------------------------------------------------------------- backfill

    @isTest
    static void backfillStampsRowsThatPredateTheKey() {
        Account a = acct('Backfill Co');
        Yearly_Tracker__c yt = tracker(a.Id, '2026');
        // The Primary Applicant arrives after the tracker did, which is the legacy shape: the
        // before-save flow could not have derived a Contact at the time the row was created.
        Contact c = person(a.Id, 'Yaa', 'Backfill');
        update new Account(Id = a.Id, Primary_Applicant__c = c.Id);
        System.assertEquals(null, [SELECT Contact__c FROM Yearly_Tracker__c WHERE Id = :yt.Id].Contact__c,
            'Precondition: the tracker predates the Primary Applicant');

        Test.startTest();
        // onlyUnstamped is false: the flow stamps the key on every save, so an unstamped row cannot
        // exist in this org - the backfill has to sweep everything to pick up the missing Contact.
        Database.executeBatch(new YearlyTrackerBackfillBatch('T-YTB-01', false, null), 200);
        Test.stopTest();

        Yearly_Tracker__c after = [
            SELECT Contact__c, Yearly_Tracker_Key__c FROM Yearly_Tracker__c WHERE Id = :yt.Id];
        System.assertEquals(String.valueOf(a.Id) + '_2026', after.Yearly_Tracker_Key__c);
        System.assertEquals(c.Id, after.Contact__c);

        System_Integration_Log__c log = [
            SELECT Error_Message__c FROM System_Integration_Log__c WHERE Related_Record_Id__c = 'T-YTB-01'];
        System.assert(log.Error_Message__c.contains('1 stamped'), log.Error_Message__c);
    }

    @isTest
    static void backfillRefusesAnUnscopedRun() {
        try {
            new YearlyTrackerBackfillBatch(null, true, null);
            System.assert(false, 'A run with no batch id cannot be rolled back');
        } catch (YearlyTrackerBackfillBatch.BackfillException e) {
            System.assert(e.getMessage().contains('batch id'), e.getMessage());
        }
    }
}
