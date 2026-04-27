@IsTest
private class MembershipRecordControllerTest {
    @IsTest
    static void getMember360_returns_payload() {
        Contact c = new Contact(LastName = 'RecordPage', FirstName = 'Demo', Email = 'demo.recordpage@example.com');
        insert c;

        c.Demo_Photo_URL__c = 'https://example.com/demo.jpg';
        update c;

        Map<String, Id> tierMap = MembershipTierTestFactory.upsertCanonicalTiers();
        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierMap.get('Premier'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-60),
            Monthly_Visit_Goal__c = 10,
            Visits_Last_30_Days__c = 8,
            Engagement_Score__c = 72,
            Risk_Level__c = 'Low',
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            Current_Monthly_Rate__c = 199.5
        );
        insert m;

        insert new Participation_Event__c(
            Membership__c = m.Id,
            Event_DateTime__c = System.now().addDays(-1),
            Participation_Source__c = 'Demo_Simulator',
            Source_Detail__c = 'Spin class — Studio B'
        );

        MembershipAutomationService.logAgent(m.Id, 'Intake', 'Welcome', 'Profile hydrated from club app.', 'Info', true);

        Test.startTest();
        MembershipRecordController.Member360Payload payload = MembershipRecordController.getMember360(m.Id);
        Test.stopTest();

        System.assertNotEquals(null, payload.profile);
        System.assertEquals(m.Id, payload.profile.membershipId);
        System.assertNotEquals(null, payload.profile.photoUrl, 'Surface Chatter photo or Contact.Demo_Photo_URL__c when no Chatter image');
        System.assertEquals('$199.50/mo', payload.profile.currentMonthlyRateLabel);
        System.assert(!payload.activities.isEmpty());
        System.assert(!payload.agentLogs.isEmpty());
    }
}
