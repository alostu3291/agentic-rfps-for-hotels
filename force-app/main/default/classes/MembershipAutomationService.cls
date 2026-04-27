public with sharing class MembershipAutomationService {

    public static final Integer MIN_FRESHMAN_TENURE_DAYS = 60;
    public static final Integer MIN_FREEZE_DAYS = 14;
    public static final Integer MAX_FREEZE_DAYS = 90;

    public static Membership_Agent_Log__c logAgent(
        Id membershipId,
        String agentRole,
        String actionType,
        String summary,
        String severity,
        Boolean simulated
    ) {
        Membership_Agent_Log__c row = new Membership_Agent_Log__c(
            Membership__c = membershipId,
            Agent_Role__c = agentRole,
            Action_Type__c = actionType,
            Summary__c = summary,
            Severity__c = severity,
            Is_Simulated__c = simulated == null ? true : simulated
        );
        insert row;
        return row;
    }

    @AuraEnabled
    public static Map<String, Object> recordParticipation(Id membershipId, String participationSource, String sourceDetail) {
        Membership__c m = [
            SELECT Id, Status__c, Monthly_Visit_Goal__c, Start_Date__c, Last_Participation_Date__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];
        if (m.Status__c == 'Frozen' || m.Status__c == 'Cancelled' || m.Status__c == 'Lapsed'
            || m.Status__c == 'On_Hold' || m.Status__c == 'Past_Due') {
            throw new AuraHandledException('Participation cannot be logged while membership is ' + m.Status__c + '.');
        }

        Participation_Event__c ev = new Participation_Event__c(
            Membership__c = membershipId,
            Event_DateTime__c = System.now(),
            Participation_Source__c = participationSource,
            Source_Detail__c = sourceDetail
        );
        insert ev;

        refreshParticipationRollups(membershipId);

        logAgent(
            membershipId,
            'Engagement',
            'Participation Recorded',
            'Recorded visit via ' + stripPicklistLabel(participationSource) +
                (String.isBlank(sourceDetail) ? '.' : (' — ' + sourceDetail)),
            'Success',
            true
        );

        runEngagementAgents(membershipId);

        Map<String, Object> out = new Map<String, Object>();
        out.put('eventId', ev.Id);
        out.put('membershipId', membershipId);
        return out;
    }

    private static String stripPicklistLabel(String apiValue) {
        if (String.isBlank(apiValue)) return 'unknown source';
        return apiValue.replace('_', ' ');
    }

    public static void refreshParticipationRollups(Id membershipId) {
        Integer visits = [
            SELECT COUNT()
            FROM Participation_Event__c
            WHERE Membership__c = :membershipId AND Event_DateTime__c = LAST_N_DAYS:30
        ];

        Participation_Event__c lastEv = null;
        List<Participation_Event__c> lastList = [
            SELECT Event_DateTime__c
            FROM Participation_Event__c
            WHERE Membership__c = :membershipId
            ORDER BY Event_DateTime__c DESC
            LIMIT 1
        ];
        Date lastDay = lastList.isEmpty() ? null : lastList[0].Event_DateTime__c.date();

        Membership__c upd = new Membership__c(
            Id = membershipId,
            Visits_Last_30_Days__c = visits,
            Last_Participation_Date__c = lastDay
        );

        Membership__c m = [
            SELECT Monthly_Visit_Goal__c, Status__c
            FROM Membership__c WHERE Id = :membershipId LIMIT 1
        ];
        Decimal goal = m.Monthly_Visit_Goal__c != null && m.Monthly_Visit_Goal__c > 0 ? m.Monthly_Visit_Goal__c : 8;
        Decimal ratio = goal > 0 ? Math.min(100, ((Decimal) visits / goal) * 100) : 50;
        upd.Engagement_Score__c = ratio.intValue();

        if (visits >= goal && (m.Status__c == 'Active' || m.Status__c == 'At_Risk')) {
            upd.Risk_Level__c = 'Low';
            if (m.Status__c == 'At_Risk') {
                upd.Status__c = 'Active';
            }
        } else if (visits < goal * 0.35 && (m.Status__c == 'Active' || m.Status__c == 'Trial')) {
            upd.Risk_Level__c = 'High';
            upd.Status__c = 'At_Risk';
        } else if (visits < goal * 0.65 && (m.Status__c == 'Active' || m.Status__c == 'Trial')) {
            upd.Risk_Level__c = 'Medium';
            if (visits < goal * 0.45) {
                upd.Status__c = 'At_Risk';
            }
        }

        update upd;
    }

    private static void runEngagementAgents(Id membershipId) {
        Membership__c m = [
            SELECT Id, Engagement_Score__c, Risk_Level__c, Status__c, Monthly_Visit_Goal__c, Visits_Last_30_Days__c
            FROM Membership__c WHERE Id = :membershipId LIMIT 1
        ];
        if (m.Status__c == 'At_Risk') {
            logAgent(
                membershipId,
                'Retention',
                'Win-Back Nudge Queued',
                'Member trending below monthly goal (' + m.Visits_Last_30_Days__c + ' / ' + m.Monthly_Visit_Goal__c +
                    '). Automated wellness check-in and guest pass offer scheduled.',
                'Warning',
                true
            );
        } else if (m.Engagement_Score__c != null && m.Engagement_Score__c >= 85) {
            logAgent(
                membershipId,
                'Growth',
                'Recognition Milestone',
                'High engagement detected. Referral prompt and loyalty perk eligibility flagged for member experience.',
                'Success',
                true
            );
        }
    }

    /** Shared policy gate for freeze requests (duration, status, tenure, annual allowance). */
    private static void assertEligibleForFreeze(Membership__c m, Integer freezeDays) {
        if (freezeDays == null || freezeDays < MIN_FREEZE_DAYS || freezeDays > MAX_FREEZE_DAYS) {
            throw new AuraHandledException(
                'Freeze duration must be between ' + MIN_FREEZE_DAYS + ' and ' + MAX_FREEZE_DAYS + ' days.'
            );
        }

        if (m.Status__c != 'Active' && m.Status__c != 'Trial' && m.Status__c != 'At_Risk') {
            throw new AuraHandledException('Freeze requests are only allowed when membership is Active, Trial, or At Risk.');
        }

        Integer tenureDays = m.Start_Date__c != null ? m.Start_Date__c.daysBetween(Date.today()) : 0;
        if (tenureDays < MIN_FRESHMAN_TENURE_DAYS && (m.Freezes_Used_Rolling_Year__c == null || m.Freezes_Used_Rolling_Year__c == 0)) {
            throw new AuraHandledException(
                'Policy: first freeze is allowed after ' + MIN_FRESHMAN_TENURE_DAYS + ' days of continuous membership.'
            );
        }

        Decimal maxFr = m.Max_Freezes_Per_Year__c != null ? m.Max_Freezes_Per_Year__c : 2;
        Decimal used = m.Freezes_Used_Rolling_Year__c != null ? m.Freezes_Used_Rolling_Year__c : 0;
        if (used >= maxFr) {
            throw new AuraHandledException('Policy: annual freeze allowance reached (' + maxFr.intValue() + ' per rolling year).');
        }
    }

    private class RoutingResult {
        Id approverId;
        String ruleLabel;
        RoutingResult(Id aid, String rule) {
            this.approverId = aid;
            this.ruleLabel = rule;
        }
    }

    /**
     * Resolution order: Location freeze approver → At-risk / high risk (manager chain) → Corporate tier (manager chain)
     * → primary membership owner.
     */
    private static RoutingResult resolveFreezeApprover(Membership__c m, Location__c loc) {
        if (loc != null && loc.Freeze_Approver__c != null) {
            return new RoutingResult(loc.Freeze_Approver__c, 'Home club designated freeze approver (Location)');
        }

        Id ownerAnchor = m.OwnerId != null ? m.OwnerId : UserInfo.getUserId();

        if ('At_Risk'.equalsIgnoreCase(m.Status__c) || 'High'.equalsIgnoreCase(m.Risk_Level__c)) {
            Id target = managerOrSelf(ownerAnchor);
            String detail = target == ownerAnchor
                ? 'Retention path — routed to membership owner (no supervisor on file)'
                : 'Retention / at-risk path — routed to membership owner\'s supervisor';
            return new RoutingResult(target, detail);
        }

        if (m.Tier_Definition__r != null && 'Corporate'.equalsIgnoreCase(m.Tier_Definition__r.Tier_Code__c)) {
            Id target = managerOrSelf(ownerAnchor);
            String detail = target == ownerAnchor
                ? 'Corporate tier — coordinator has no manager; routed to membership owner'
                : 'Corporate tier — escalated to coordinator\'s manager for employer-linked accounts';
            return new RoutingResult(target, detail);
        }

        return new RoutingResult(ownerAnchor, 'Standard routing — primary membership owner');
    }

    private static Id managerOrSelf(Id userId) {
        if (userId == null) {
            return UserInfo.getUserId();
        }
        User u = [SELECT ManagerId FROM User WHERE Id = :userId LIMIT 1];
        return u.ManagerId != null ? u.ManagerId : userId;
    }

    /**
     * Simulates member-led freeze intent: validates policy, routes an approval Task to the right user, logs agent steps.
     * Does not change membership status (approval is still pending conceptually).
     */
    @AuraEnabled
    public static Map<String, Object> simulateFreezeApprovalRequest(Id membershipId, Integer freezeDays, String reason) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }

        Membership__c m = [
            SELECT Id, OwnerId, Status__c, Start_Date__c,
                   Tier_Definition__r.Tier_Code__c,
                   Risk_Level__c,
                   Freezes_Used_Rolling_Year__c, Max_Freezes_Per_Year__c,
                   Contact__c, Contact__r.Name,
                   Location__r.Id, Location__r.Freeze_Approver__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        assertEligibleForFreeze(m, freezeDays);

        Location__c locRow = m.Location__r;
        RoutingResult route = resolveFreezeApprover(m, locRow);

        User approver = [SELECT Id, Name FROM User WHERE Id = :route.approverId LIMIT 1];

        String memberLabel = m.Contact__r != null ? m.Contact__r.Name : 'Member';
        String reasonLine = String.isBlank(reason) ? '(no reason supplied)' : reason.trim();
        if (reasonLine.length() > 2000) {
            reasonLine = reasonLine.substring(0, 1997) + '...';
        }

        String body =
            'FREEZE_DAYS:' +
            freezeDays +
            '\n' +
            'Simulated freeze approval request\n' +
            'Duration: ' +
            freezeDays +
            ' days\n' +
            'Member reason: ' +
            reasonLine +
            '\nRouting rule: ' +
            route.ruleLabel +
            '\nPolicy checks passed (tenure, allowance, status). Execute billing pause only after formal approval.';

        Task t = new Task(
            Subject = 'Approve membership freeze — ' + memberLabel,
            Description = body,
            OwnerId = route.approverId,
            WhatId = membershipId,
            WhoId = m.Contact__c,
            Status = 'Not Started',
            Priority = 'Normal',
            ActivityDate = Date.today()
        );

        Boolean taskOk = true;
        String taskErr = '';
        try {
            insert t;
        } catch (Exception ex) {
            taskOk = false;
            taskErr = ex.getMessage();
            logAgent(
                membershipId,
                'Policy_Billing',
                'Freeze Routing Exception',
                'Could not assign approval task (permissions or validation). Approver intended: ' +
                    approver.Name +
                    '. Error: ' +
                    taskErr,
                'Warning',
                true
            );
        }

        logAgent(
            membershipId,
            'Intake',
            'Freeze Intent Captured',
            'Member agent recorded freeze request for ' +
                freezeDays +
                ' days. Reason summary: ' +
            (String.isBlank(reason) ? '—' : abbrevReason(reason)) +
                '. Pending human approval before status change.',
            'Info',
            true
        );

        logAgent(
            membershipId,
            'Policy_Billing',
            taskOk ? 'Approver Routed' : 'Approver Routing Failed',
            taskOk
                ? ('Freeze approval task assigned to ' +
                    approver.Name +
                    '. Rule: ' +
                    route.ruleLabel)
                : ('Routing logic selected ' +
                    approver.Name +
                    ' but task was not created — see prior warning.'),
            taskOk ? 'Success' : 'Warning',
            true
        );

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.put('approverId', route.approverId);
        out.put('approverName', approver.Name);
        out.put('routingRule', route.ruleLabel);
        out.put('taskId', taskOk ? t.Id : null);
        out.put('taskCreated', taskOk);
        return out;
    }

    public class FreezeTaskSummary {
        @AuraEnabled public Id taskId;
        @AuraEnabled public Id membershipId;
        @AuraEnabled public String membershipNumber;
        @AuraEnabled public String memberName;
        @AuraEnabled public String locationName;
        @AuraEnabled public String subject;
        @AuraEnabled public Integer freezeDays;
        @AuraEnabled public Date activityDate;
        @AuraEnabled public String ownerName;
        @AuraEnabled public String reasonSnippet;
    }

    /** Pending freeze-approval tasks for the membership record page. */
    @AuraEnabled(cacheable=true)
    public static List<FreezeTaskSummary> getPendingFreezeTasksForMembership(Id membershipId) {
        List<FreezeTaskSummary> out = new List<FreezeTaskSummary>();
        if (membershipId == null) {
            return out;
        }
        List<Task> tasks = queryOpenFreezeTasksByWhatIds(new Set<Id>{ membershipId });
        Map<Id, Membership__c> memMap = loadMembershipLabels(new Set<Id>{ membershipId });
        for (Task t : tasks) {
            out.add(toFreezeTaskSummary(t, memMap));
        }
        return out;
    }

    /** Pending freeze tasks for memberships in scope (same location filter as Command Center). */
    @AuraEnabled(cacheable=true)
    public static List<FreezeTaskSummary> getPendingFreezeTasksForWorkspace(String locationIdFilter) {
        List<FreezeTaskSummary> out = new List<FreezeTaskSummary>();
        Id locId = parseWorkspaceLocationId(locationIdFilter);

        List<Membership__c> memScope = locId == null
            ? [SELECT Id FROM Membership__c LIMIT 500]
            : [SELECT Id FROM Membership__c WHERE Location__c = :locId LIMIT 500];

        if (memScope.isEmpty()) {
            return out;
        }
        Set<Id> mids = new Map<Id, Membership__c>(memScope).keySet();
        List<Task> tasks = queryOpenFreezeTasksByWhatIds(mids);
        Map<Id, Membership__c> memMap = loadMembershipLabels(mids);
        for (Task t : tasks) {
            if (memMap.containsKey(t.WhatId)) {
                out.add(toFreezeTaskSummary(t, memMap));
            }
        }
        return out;
    }

    /** Approve: activate freeze on membership (same rules as requestFreeze), then complete the task. */
    @AuraEnabled
    public static Map<String, Object> approveFreezeFromTask(Id taskId) {
        if (taskId == null) {
            throw new AuraHandledException('Task id is required.');
        }
        Task t = [
            SELECT Id, WhatId, Subject, Description, Status, IsClosed
            FROM Task
            WHERE Id = :taskId
            LIMIT 1
        ];
        assertFreezeApprovalTask(t);

        Integer days = parseFreezeDaysFromTask(t);
        if (days == null) {
            throw new AuraHandledException(
                'Could not read freeze duration from this task. Ask the member to submit a new freeze request.'
            );
        }

        Map<String, Object> freezeResult = requestFreeze(t.WhatId, days);

        update new Task(Id = t.Id, Status = 'Completed');

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.putAll(freezeResult);
        return out;
    }

    /** Decline: complete task without freezing (audit trail in description). */
    @AuraEnabled
    public static Map<String, Object> rejectFreezeFromTask(Id taskId) {
        if (taskId == null) {
            throw new AuraHandledException('Task id is required.');
        }
        Task t = [
            SELECT Id, WhatId, Subject, Description, Status, IsClosed
            FROM Task
            WHERE Id = :taskId
            LIMIT 1
        ];
        assertFreezeApprovalTask(t);

        String taskDescBody = t.Description != null ? t.Description : '';
        taskDescBody +=
            '\n\n[Rejected ' +
            System.now().formatGmt('yyyy-MM-dd HH:mm\'Z\'') +
            ' — ' +
            UserInfo.getName() +
            ']';

        if (taskDescBody.length() > 32000) {
            taskDescBody = taskDescBody.substring(0, 31997) + '...';
        }

        update new Task(Id = t.Id, Status = 'Completed', Description = taskDescBody);

        logAgent(t.WhatId, 'Policy_Billing', 'Freeze Request Declined', 'Approver declined freeze request (task closed).', 'Warning', true);

        return new Map<String, Object>{ 'success' => true };
    }

    private static Id parseWorkspaceLocationId(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        try {
            return Id.valueOf(raw);
        } catch (Exception e) {
            return null;
        }
    }

    private static List<Task> queryOpenFreezeTasksByWhatIds(Set<Id> whatIds) {
        if (whatIds == null || whatIds.isEmpty()) {
            return new List<Task>();
        }
        return [
            SELECT Id, WhatId, Subject, Description, ActivityDate, Status, Owner.Name
            FROM Task
            WHERE WhatId IN :whatIds AND IsClosed = FALSE AND Subject LIKE 'Approve membership freeze%'
            ORDER BY ActivityDate ASC NULLS LAST, CreatedDate DESC
            LIMIT 100
        ];
    }

    private static Map<Id, Membership__c> loadMembershipLabels(Set<Id> mids) {
        return new Map<Id, Membership__c>(
            [
                SELECT Id, Name, Contact__r.Name, Location__r.Name
                FROM Membership__c
                WHERE Id IN :mids
            ]
        );
    }

    private static FreezeTaskSummary toFreezeTaskSummary(Task t, Map<Id, Membership__c> memMap) {
        FreezeTaskSummary row = new FreezeTaskSummary();
        row.taskId = t.Id;
        row.membershipId = t.WhatId;
        Membership__c m = memMap != null ? memMap.get(t.WhatId) : null;
        row.membershipNumber = m != null ? m.Name : '';
        row.memberName = m != null && m.Contact__r != null ? m.Contact__r.Name : '';
        row.locationName = m != null && m.Location__r != null ? m.Location__r.Name : '';
        row.subject = t.Subject;
        row.freezeDays = parseFreezeDaysFromTask(t);
        row.activityDate = t.ActivityDate;
        row.ownerName = t.Owner != null ? t.Owner.Name : '';
        String d = t.Description != null ? t.Description : '';
        row.reasonSnippet = abbrevReasonLine(d.replace('\n', ' '), 120);
        return row;
    }

    private static String abbrevReasonLine(String s, Integer maxLen) {
        if (String.isBlank(s)) {
            return '';
        }
        String t = s.trim();
        if (t.length() <= maxLen) {
            return t;
        }
        return t.substring(0, maxLen - 1) + '…';
    }

    private static void assertFreezeApprovalTask(Task t) {
        if (t.IsClosed == true || t.Status == 'Completed') {
            throw new AuraHandledException('This task is already completed.');
        }
        if (t.WhatId == null || t.WhatId.getSObjectType() != Membership__c.SObjectType) {
            throw new AuraHandledException('This task is not linked to a membership.');
        }
        if (t.Subject == null || !t.Subject.startsWith('Approve membership freeze')) {
            throw new AuraHandledException('This is not a freeze approval task.');
        }
    }

    private static Integer parseFreezeDaysFromTask(Task t) {
        if (t == null) {
            return null;
        }
        String haystack = '';
        if (String.isNotBlank(t.Description)) {
            haystack += t.Description + '\n';
        }
        if (String.isNotBlank(t.Subject)) {
            haystack += t.Subject;
        }
        Pattern p1 = Pattern.compile('(?i)FREEZE_DAYS:\\s*(\\d+)');
        Matcher m1 = p1.matcher(haystack);
        if (m1.find()) {
            return Integer.valueOf(m1.group(1));
        }
        Pattern p2 = Pattern.compile('(?i)Duration:\\s*(\\d+)\\s*day');
        Matcher m2 = p2.matcher(haystack);
        if (m2.find()) {
            return Integer.valueOf(m2.group(1));
        }
        return null;
    }

    private static String abbrevReason(String r) {
        String s = r.trim();
        return s.length() > 160 ? s.substring(0, 157) + '...' : s;
    }

    /**
     * Simulates billing delinquency: Collections agent revokes access, sets status to On Hold, logs dunning email.
     */
    @AuraEnabled
    public static Map<String, Object> simulateDelinquentDues(Id membershipId) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }

        Membership__c m = [
            SELECT Id, Status__c, Contact__c, Contact__r.Name, Contact__r.Email, Current_Monthly_Rate__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        Set<String> allowed = new Set<String>{ 'Active', 'Trial', 'At_Risk' };
        if (!allowed.contains(m.Status__c)) {
            throw new AuraHandledException(
                'Simulation runs when membership is Active, Trial, or At Risk. Current status: ' + m.Status__c + '.'
            );
        }

        String priorStatus = m.Status__c;
        String memberName = m.Contact__r != null ? m.Contact__r.Name : 'Member';
        String email =
            (m.Contact__r != null && !String.isBlank(m.Contact__r.Email)) ? m.Contact__r.Email : null;
        String emailLabel = email != null ? email : '(no email on contact — SMS or call fallbacks only)';

        Datetime sentAt = System.now();

        Decimal monthlyRate = m.Current_Monthly_Rate__c != null ? m.Current_Monthly_Rate__c : Decimal.valueOf('149');
        Decimal exposure = (monthlyRate * Decimal.valueOf('2.35')).setScale(2);

        update new Membership__c(
            Id = membershipId,
            Status__c = 'On_Hold',
            Dues_Current__c = false,
            Last_Collections_Email_Sent__c = sentAt,
            Collections_Exposure_Amount__c = exposure
        );

        logAgent(
            membershipId,
            'Collections',
            'Physical Access Revoked',
            'Dues past due — member status moved to On Hold. Access control and mobile entry disabled until balance is cleared. Prior status: ' +
                priorStatus +
                '.',
            'Critical',
            true
        );

        logAgent(
            membershipId,
            'Collections',
            'Collections Email Dispatched',
            'Simulated payment reminder sent to ' +
                emailLabel +
                '. Template PAYMENT_DUE_ACCESS_HOLD includes amount due summary, secure pay portal link, and reinstatement timeline. Message ID sim: COL-' +
                String.valueOf(membershipId).substring(0, 8).toUpperCase() +
                '-' +
                String.valueOf(System.now().getTime()),
            'Warning',
            true
        );

        logAgent(
            membershipId,
            'Policy_Billing',
            'ACS & Property Management Sync',
            'Billing hold filed. Instruct door readers, POS, and property app to block check-in until Dues Current is restored — align with finance when AR is connected.',
            'Warning',
            true
        );

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.put('priorStatus', priorStatus);
        out.put('newStatus', 'On_Hold');
        out.put('emailRecipient', emailLabel);
        out.put('emailSentAt', sentAt);
        out.put('collectionsExposure', exposure);
        return out;
    }

    /**
     * Clears simulation/demo state for this membership: Active status, dues & freeze flags,
     * deletes simulated agent logs and (when permitted) freeze-approval Tasks on this membership.
     */
    @AuraEnabled
    public static Map<String, Object> resetMembershipSimulations(Id membershipId) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }

        update new Membership__c(
            Id = membershipId,
            Status__c = 'Active',
            Dues_Current__c = true,
            Last_Collections_Email_Sent__c = null,
            Freeze_Start_Date__c = null,
            Freeze_End_Date__c = null,
            Freezes_Used_Rolling_Year__c = 0,
            Collections_Exposure_Amount__c = null
        );

        List<Membership_Agent_Log__c> simLogs = [
            SELECT Id
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :membershipId AND Is_Simulated__c = TRUE
        ];
        delete simLogs;

        List<Task> freezeTasks = [
            SELECT Id
            FROM Task
            WHERE WhatId = :membershipId AND Subject LIKE 'Approve membership freeze%'
        ];

        Integer tasksRemoved = 0;
        if (!freezeTasks.isEmpty()) {
            Database.DeleteResult[] taskResults = Database.delete(freezeTasks, false);
            for (Database.DeleteResult dr : taskResults) {
                if (dr.isSuccess()) {
                    tasksRemoved++;
                }
            }
        }

        List<Task> collTasks = [
            SELECT Id
            FROM Task
            WHERE WhatId = :membershipId AND Subject LIKE 'MEM-COLL ·%'
        ];
        Integer collRemoved = 0;
        if (!collTasks.isEmpty()) {
            Database.DeleteResult[] ctr = Database.delete(collTasks, false);
            for (Database.DeleteResult dr : ctr) {
                if (dr.isSuccess()) {
                    collRemoved++;
                }
            }
        }

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.put('simulatedLogsRemoved', simLogs.size());
        out.put('freezeTasksRemoved', tasksRemoved);
        out.put('freezeTasksAttempted', freezeTasks.size());
        out.put('collectionsTasksRemoved', collRemoved);
        return out;
    }

    @AuraEnabled
    public static Map<String, Object> requestFreeze(Id membershipId, Integer freezeDays) {
        Membership__c m = [
            SELECT Id, Status__c, Start_Date__c, Freezes_Used_Rolling_Year__c, Max_Freezes_Per_Year__c,
                   Freeze_Start_Date__c, Freeze_End_Date__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        assertEligibleForFreeze(m, freezeDays);

        Decimal usedNow = m.Freezes_Used_Rolling_Year__c != null ? m.Freezes_Used_Rolling_Year__c : 0;

        Date start = Date.today();
        Date endDate = start.addDays(freezeDays);

        update new Membership__c(
            Id = membershipId,
            Status__c = 'Frozen',
            Freeze_Start_Date__c = start,
            Freeze_End_Date__c = endDate,
            Freezes_Used_Rolling_Year__c = usedNow + 1
        );

        logAgent(
            membershipId,
            'Policy_Billing',
            'Freeze Activated',
            'Freeze approved for ' + freezeDays + ' days (' + start.format() + ' – ' + endDate.format() +
                '). Billing pause flag conceptual — sync with finance system when connected.',
            'Success',
            true
        );
        logAgent(
            membershipId,
            'System',
            'Compliance Check',
            'Validated tenure, rolling freeze count, and duration bounds. Audit reference: FREEZE-' + String.valueOf(membershipId).substring(0, 8),
            'Info',
            true
        );

        Map<String, Object> out = new Map<String, Object>();
        out.put('freezeEnd', endDate);
        out.put('membershipId', membershipId);
        return out;
    }
}
