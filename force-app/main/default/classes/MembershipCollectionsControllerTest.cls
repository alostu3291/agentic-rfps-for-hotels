@IsTest
private class MembershipCollectionsControllerTest {
    @IsTest
    static void workspace_and_bundle_return_rows() {
        Map<String, Id> tierMap = MembershipTierTestFactory.upsertCanonicalTiers();
        Contact c = new Contact(LastName = 'CollWS');
        insert c;
        Location__c loc = new Location__c(Name = 'Collections Test Club', Active__c = true);
        insert loc;

        Decimal rate = Decimal.valueOf('120');
        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Location__c = loc.Id,
            Tier_Definition__c = tierMap.get('Access'),
            Status__c = 'At_Risk',
            Start_Date__c = Date.today().addDays(-100),
            Monthly_Visit_Goal__c = 6,
            Risk_Level__c = 'High',
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            Current_Monthly_Rate__c = rate,
            Collections_Exposure_Amount__c = rate * Decimal.valueOf('2')
        );
        insert m;

        Test.startTest();
        List<MembershipCollectionsController.CollectionsWorkspaceRow> ws = MembershipCollectionsController.getCollectionsWorkspaceRows(
            ''
        );
        MembershipCollectionsController.MembershipCollectionsBundle bundle = MembershipCollectionsController.getMembershipCollectionsBundle(
            m.Id
        );
        Map<String, Object> sim = MembershipCollectionsController.simulateCollectionsQueue(m.Id);
        Map<String, Object> act = MembershipCollectionsController.recordCollectionsStaffAction(
            m.Id,
            'EMAIL_PAYMENT_REMINDER'
        );
        Test.stopTest();

        System.assert(!ws.isEmpty(), 'Workspace should list at-risk membership');
        System.assertEquals(formatMoney(rate * Decimal.valueOf('2')), ws[0].exposureLabel);
        System.assertEquals(2, sim.get('tasksCreated'));
        System.assertEquals(true, act.get('success'));

        MembershipCollectionsController.MembershipCollectionsBundle bundle2 = MembershipCollectionsController.getMembershipCollectionsBundle(m.Id);
        System.assert(bundle2.openTasks.size() >= 2, 'Open collection tasks expected');
        System.assert(bundle2.completedTasks.size() >= 1, 'Logged staff action creates completed task');
    }

    private static String formatMoney(Decimal amt) {
        return '$' + String.valueOf(amt.setScale(2));
    }
}
