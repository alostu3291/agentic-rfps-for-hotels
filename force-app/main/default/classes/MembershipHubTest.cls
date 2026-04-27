@IsTest
private class MembershipHubTest {
    @testSetup
    static void seedTiers() {
        MembershipTierTestFactory.upsertCanonicalTiers();
    }

    private static Id tierId(String tierCode) {
        return [SELECT Id FROM Membership_Tier_Definition__c WHERE Tier_Code__c = :tierCode LIMIT 1].Id;
    }

    @IsTest
    static void dashboard_and_logs_smoke() {
        Contact c = new Contact(LastName = 'MemberTest');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-90),
            Monthly_Visit_Goal__c = 8,
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0
        );
        insert m;

        MembershipAutomationService.logAgent(m.Id, 'System', 'Unit Test', 'Smoke log', 'Info', true);

        MembershipCommandCenterController.DashboardData dash = MembershipCommandCenterController.getDashboardData('');
        System.assertNotEquals(null, dash);

        List<Membership_Agent_Log__c> logs = MembershipCommandCenterController.getRecentAgentLogs(m.Id);
        System.assert(!logs.isEmpty());

        MembershipAutomationService.recordParticipation(m.Id, 'Demo_Simulator', 'Unit test visit');

        List<MembershipInsightService.LiveInsight> live = MembershipInsightService.getLiveInsights(m.Id);
        System.assert(!live.isEmpty(), 'Insights should render for membership');
    }

    @IsTest
    static void freeze_policy_blocks_first_freeze_under_tenure() {
        Contact c = new Contact(LastName = 'FreezeTest');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-10),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0
        );
        insert m;

        Boolean threw = false;
        try {
            MembershipAutomationService.requestFreeze(m.Id, 30);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'First freeze should require tenure');
    }

    @IsTest
    static void simulate_freeze_routes_and_creates_task() {
        Contact c = new Contact(LastName = 'SimFreeze');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-90),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            OwnerId = UserInfo.getUserId()
        );
        insert m;

        Test.startTest();
        Map<String, Object> out = MembershipAutomationService.simulateFreezeApprovalRequest(m.Id, 30, 'Travel');
        Test.stopTest();

        System.assertEquals(true, out.get('success'));
        System.assertEquals(true, out.get('taskCreated'));

        List<Task> tasks = [SELECT Id, OwnerId, Subject FROM Task WHERE WhatId = :m.Id];
        System.assertEquals(1, tasks.size());

        Integer logCt = [
            SELECT COUNT()
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :m.Id AND Action_Type__c IN ('Freeze Intent Captured', 'Approver Routed')
        ];
        System.assertEquals(2, logCt);
    }

    @IsTest
    static void approve_freeze_task_activates_membership_and_closes_task() {
        Contact c = new Contact(LastName = 'ApprFreeze');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-90),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            OwnerId = UserInfo.getUserId()
        );
        insert m;

        Map<String, Object> sim = MembershipAutomationService.simulateFreezeApprovalRequest(m.Id, 28, 'Travel');
        System.assertEquals(true, sim.get('taskCreated'));
        Id tid = (Id) sim.get('taskId');
        System.assertNotEquals(null, tid);

        Test.startTest();
        Map<String, Object> app = MembershipAutomationService.approveFreezeFromTask(tid);
        Test.stopTest();

        System.assertEquals(true, app.get('success'));

        Membership__c afterM = [
            SELECT Status__c, Freeze_Start_Date__c, Freeze_End_Date__c
            FROM Membership__c
            WHERE Id = :m.Id
        ];
        System.assertEquals('Frozen', afterM.Status__c);
        System.assertNotEquals(null, afterM.Freeze_Start_Date__c);
        System.assertNotEquals(null, afterM.Freeze_End_Date__c);

        Task tAfter = [SELECT Status, IsClosed FROM Task WHERE Id = :tid];
        System.assertEquals(true, tAfter.IsClosed);
    }

    @IsTest
    static void simulate_delinquent_dues_sets_on_hold_and_logs() {
        Contact c = new Contact(LastName = 'PastDue', Email = 'past.due@test.example.org');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-120),
            Monthly_Visit_Goal__c = 8,
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            OwnerId = UserInfo.getUserId(),
            Dues_Current__c = true
        );
        insert m;

        Test.startTest();
        Map<String, Object> out = MembershipAutomationService.simulateDelinquentDues(m.Id);
        Test.stopTest();

        System.assertEquals(true, out.get('success'));
        System.assertEquals('On_Hold', out.get('newStatus'));

        Membership__c after = [
            SELECT Status__c, Dues_Current__c, Last_Collections_Email_Sent__c
            FROM Membership__c
            WHERE Id = :m.Id
        ];
        System.assertEquals('On_Hold', after.Status__c);
        System.assertEquals(false, after.Dues_Current__c);
        System.assertNotEquals(null, after.Last_Collections_Email_Sent__c);

        Integer logCt = [
            SELECT COUNT()
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :m.Id AND Agent_Role__c = 'Collections'
        ];
        System.assertEquals(2, logCt);
    }

    @IsTest
    static void reset_membership_simulations_restores_defaults() {
        Contact c = new Contact(LastName = 'ResetSim', Email = 'reset.sim@test.example.org');
        insert c;

        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-120),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            OwnerId = UserInfo.getUserId(),
            Dues_Current__c = true
        );
        insert m;

        MembershipAutomationService.simulateDelinquentDues(m.Id);
        System.assertEquals('On_Hold', [SELECT Status__c FROM Membership__c WHERE Id = :m.Id].Status__c);

        Test.startTest();
        Map<String, Object> out = MembershipAutomationService.resetMembershipSimulations(m.Id);
        Test.stopTest();

        System.assertEquals(true, out.get('success'));

        Membership__c after = [
            SELECT Status__c, Dues_Current__c, Last_Collections_Email_Sent__c, Freeze_Start_Date__c, Freeze_End_Date__c,
                   Freezes_Used_Rolling_Year__c
            FROM Membership__c
            WHERE Id = :m.Id
        ];
        System.assertEquals('Active', after.Status__c);
        System.assertEquals(true, after.Dues_Current__c);
        System.assertEquals(null, after.Last_Collections_Email_Sent__c);
        System.assertEquals(null, after.Freeze_Start_Date__c);
        System.assertEquals(null, after.Freeze_End_Date__c);
        System.assertEquals(0, after.Freezes_Used_Rolling_Year__c);

        System.assertEquals(0, [SELECT COUNT() FROM Membership_Agent_Log__c WHERE Membership__c = :m.Id]);
    }

    @IsTest
    static void purge_clears_hub_custom_objects() {
        Contact c = new Contact(LastName = 'PurgeHub');
        insert c;
        Location__c loc = new Location__c(Name = 'Test Purge Loc', Active__c = true);
        insert loc;
        Membership__c m = new Membership__c(
            Contact__c = c.Id,
            Location__c = loc.Id,
            Tier_Definition__c = tierId('Access'),
            Status__c = 'Active',
            Start_Date__c = Date.today(),
            Monthly_Visit_Goal__c = 6,
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0
        );
        insert m;
        insert new Participation_Event__c(
            Membership__c = m.Id,
            Event_DateTime__c = System.now(),
            Participation_Source__c = 'Mobile_App_Check_In'
        );
        MembershipAutomationService.logAgent(m.Id, 'System', 'Purge Test', 'Row', 'Info', true);

        MembershipDemoService.purgeDemoWorkspace();
        System.assertEquals(0, [SELECT COUNT() FROM Membership__c]);
        System.assertEquals(0, [SELECT COUNT() FROM Location__c]);
        System.assertEquals(0, [SELECT COUNT() FROM Participation_Event__c]);
        System.assertEquals(0, [SELECT COUNT() FROM Membership_Agent_Log__c]);
        System.assertEquals(1, [SELECT COUNT() FROM Contact WHERE LastName = 'PurgeHub']);
    }
}
