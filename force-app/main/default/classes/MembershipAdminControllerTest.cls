@IsTest
private class MembershipAdminControllerTest {
    @IsTest
    static void loadAdminConsole_returns_structures() {
        Map<String, Id> bMap = new Map<String, Id>();
        List<Benefit_Definition__c> bRows = new List<Benefit_Definition__c>{
            new Benefit_Definition__c(
                Name = 'Test benefit',
                Category__c = 'Digital',
                Summary__c = 'Unit test',
                Sort_Order__c = 1
            )
        };
        insert bRows;
        bMap.put('Test benefit', bRows[0].Id);

        insert new Membership_Tier_Benefit__c(
            Benefit_Definition__c = bMap.get('Test benefit'),
            Membership_Tier__c = 'Select'
        );

        Location__c loc = new Location__c(Name = 'Test City Club', Active__c = true, Sort_Order__c = 10);
        insert loc;
        insert new Location_Access_Price__c(
            Location__c = loc.Id,
            Membership_Tier__c = 'Access',
            Monthly_Rate__c = 90,
            Access_Scope__c = 'Home_Club_Only'
        );

        insert new Promotion_Campaign__c(
            Name = 'Test promo',
            Promo_Code__c = 'TEST-1',
            Discount_Percent__c = 0.1,
            Primary_Agent_Role__c = 'Growth',
            Campaign_Summary__c = 'Test',
            Active__c = true
        );

        Test.startTest();
        MembershipAdminController.AdminConsolePayload p = MembershipAdminController.loadAdminConsole();
        Test.stopTest();

        System.assertNotEquals(null, p);
        System.assert(!p.tiers.isEmpty());
        System.assertEquals(1, p.benefits.size());
        System.assert(p.tierBenefitIncluded != null);
        System.assert(p.tierBenefitIncluded.get('Select').get(String.valueOf(bRows[0].Id)) == true);
        System.assertEquals(1, p.pricingGrid.size());
        System.assertEquals(1, p.promotions.size());
    }
}
