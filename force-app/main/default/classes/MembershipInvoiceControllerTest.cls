@IsTest
private class MembershipInvoiceControllerTest {
    @IsTest
    static void getRecentInvoices_returns_rows() {
        Map<String, Id> tierMap = MembershipTierTestFactory.upsertCanonicalTiers();
        Contact c = new Contact(LastName = 'InvoiceTest');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierMap.get('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today(),
            Monthly_Visit_Goal__c = 6,
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0
        );
        insert m;

        insert new List<Membership_Invoice__c>{
            new Membership_Invoice__c(
                Membership__c = m.Id,
                Invoice_Date__c = Date.today().addMonths(-1),
                Total_Amount__c = 129,
                Status__c = 'Paid',
                Billing_Period_Label__c = 'Prior month',
                Summary_Line__c = 'Monthly dues'
            ),
            new Membership_Invoice__c(
                Membership__c = m.Id,
                Invoice_Date__c = Date.today(),
                Total_Amount__c = 129,
                Status__c = 'Open',
                Billing_Period_Label__c = 'Current',
                Summary_Line__c = 'Statement open'
            )
        };

        Test.startTest();
        List<MembershipInvoiceController.InvoiceRow> rows = MembershipInvoiceController.getRecentInvoices(m.Id, 10);
        Test.stopTest();

        System.assertEquals(2, rows.size());
        System.assertEquals('Open', rows[0].statusApi);
    }

    @IsTest
    static void getRecentInvoices_null_membership_returns_empty() {
        System.assertEquals(0, MembershipInvoiceController.getRecentInvoices(null, 5).size());
    }

    @IsTest
    static void getContractSnapshot_returns_summary() {
        Map<String, Id> tierMap = MembershipTierTestFactory.upsertCanonicalTiers();
        Contact c = new Contact(LastName = 'Snap', FirstName = 'Contract');
        insert c;
        Location__c loc = new Location__c(Name = 'Chicago Demo Club', Active__c = true);
        insert loc;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Location__c = loc.Id,
            Tier_Definition__c = tierMap.get('Premier'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-60),
            Monthly_Visit_Goal__c = 8,
            Current_Monthly_Rate__c = 215,
            Dues_Current__c = true,
            Contract_Language__c = 'English_United_States',
            Billing_Agreement__c = 'Monthly_Autopay_Card',
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0
        );
        insert m;

        Test.startTest();
        MembershipInvoiceController.ContractSnapshot s = MembershipInvoiceController.getContractSnapshot(m.Id);
        Test.stopTest();

        System.assertEquals('Contract Snap', s.memberName);
        System.assertEquals('Chicago Demo Club', s.homeClubName);
        System.assert(s.accessScopeNarrative != null && s.accessScopeNarrative.length() > 5);
        System.assert(s.billingAgreementLabel.contains('autopay'));
        System.assert(s.contractLanguageLabel.contains('English'));
        System.assert(s.currentRateDisplay.contains('215'));
    }
}
