@isTest
public class TestDataFactory {

    public static Account createAccount(String name, Boolean doInsert) {
        Account acc = new Account(
            Name = (name != null ? name : 'Test Account'),
            BillingStreet = '123 Main St',
            BillingCity = 'San Francisco',
            BillingState = 'CA',
            BillingPostalCode = '94105',
            BillingCountry = 'US',
            Phone = '415-555-1234'
        );
        if (doInsert) insert acc;
        return acc;
    }

    public static Contact createContact(Id accountId, String firstName, String lastName, Boolean doInsert) {
        Contact c = new Contact(
            FirstName = (firstName != null ? firstName : 'Test'),
            LastName = (lastName != null ? lastName : 'Contact'),
            AccountId = accountId,
            Email = 'test.' + lastName + '@example.com',
            Phone = '415-555-5678'
        );
        if (doInsert) insert c;
        return c;
    }

    public static Opportunity createOpportunity(Id accountId, String name, String stageName, Date closeDate, Decimal amount, Boolean doInsert) {
        Opportunity opp = new Opportunity(
            Name = (name != null ? name : 'Test Opportunity'),
            AccountId = accountId,
            StageName = (stageName != null ? stageName : 'Prospecting'),
            CloseDate = (closeDate != null ? closeDate : Date.today().addDays(30)),
            Amount = (amount != null ? amount : 10000)
        );
        if (doInsert) insert opp;
        return opp;
    }

    public static List<Opportunity> createOpportunities(Id accountId, Integer count, String stageName, Date closeDate, Boolean doInsert) {
        List<Opportunity> opps = new List<Opportunity>();
        for (Integer i = 0; i < count; i++) {
            opps.add(new Opportunity(
                Name = 'Test Opportunity ' + i,
                AccountId = accountId,
                StageName = (stageName != null ? stageName : 'Prospecting'),
                CloseDate = (closeDate != null ? closeDate : Date.today().addDays(30 + i)),
                Amount = 1000 * (i + 1)
            ));
        }
        if (doInsert) insert opps;
        return opps;
    }

    public static Contract createContract(Id accountId, Integer contractTermMonths, Boolean doInsert) {
        Contract c = new Contract(
            AccountId = accountId,
            ContractTerm = (contractTermMonths != null ? contractTermMonths : 12),
            StartDate = Date.today(),
            Status = 'Draft'
        );
        if (doInsert) insert c;
        return c;
    }

    public static Order createOrder(Id accountId, Id contractId, Boolean doInsert) {
        Order o = new Order(
            AccountId = accountId,
            ContractId = contractId,
            EffectiveDate = Date.today(),
            Status = 'Draft'
        );
        if (doInsert) insert o;
        return o;
    }

    public static Product2 createProduct(String name, Boolean doInsert) {
        Product2 prod = new Product2(
            Name = (name != null ? name : 'Test Product'),
            IsActive = true
        );
        if (doInsert) insert prod;
        return prod;
    }

    public static PricebookEntry createPricebookEntry(Id productId, Decimal unitPrice, Boolean doInsert) {
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = productId,
            UnitPrice = (unitPrice != null ? unitPrice : 100),
            IsActive = true
        );
        if (doInsert) insert pbe;
        return pbe;
    }

    public static OrderItem createOrderItem(Id orderId, Id pricebookEntryId, Integer quantity, Decimal unitPrice, Boolean doInsert) {
        OrderItem oi = new OrderItem(
            OrderId = orderId,
            PricebookEntryId = pricebookEntryId,
            Quantity = (quantity != null ? quantity : 1),
            UnitPrice = (unitPrice != null ? unitPrice : 100)
        );
        if (doInsert) insert oi;
        return oi;
    }

    public static User createStandardUser(String firstName, String lastName, Boolean doInsert) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String un = firstName.toLowerCase() + '.' + lastName.toLowerCase() + '@sfdcdev3.test.com';
        User u = new User(
            FirstName = firstName,
            LastName = lastName,
            Email = un,
            Username = un,
            Alias = (firstName.substring(0, 1) + lastName.substring(0, Math.min(4, lastName.length()))).toLowerCase(),
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = p.Id
        );
        if (doInsert) insert u;
        return u;
    }
}