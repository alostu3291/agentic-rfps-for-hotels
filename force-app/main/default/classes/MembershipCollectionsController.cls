public with sharing class MembershipCollectionsController {

    /** Distinct Subject prefix for membership collections-queue tasks (open + logged work). */
    public static final String COLL_TASK_PREFIX = 'MEM-COLL ·';

    public class CollectionsWorkspaceRow {
        @AuraEnabled public Id membershipId;
        @AuraEnabled public String membershipNumber;
        @AuraEnabled public String memberName;
        @AuraEnabled public String locationName;
        @AuraEnabled public String statusApi;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public String riskLevel;
        @AuraEnabled public String exposureLabel;
        @AuraEnabled public Decimal exposureAmount;
        @AuraEnabled public Integer openTaskCount;
        @AuraEnabled public String overdueHint;
    }

    public class CollectionsTaskRow {
        @AuraEnabled public Id taskId;
        @AuraEnabled public String subject;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Date activityDate;
        @AuraEnabled public Boolean isClosed;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public String completedLabel;
        @AuraEnabled public String snippet;
    }

    public class CollectionsAgentLine {
        @AuraEnabled public String id;
        @AuraEnabled public String actionType;
        @AuraEnabled public String summary;
        @AuraEnabled public String whenLabel;
        @AuraEnabled public String severity;
    }

    public class MembershipCollectionsBundle {
        @AuraEnabled public Decimal exposureAmount;
        @AuraEnabled public String exposureLabel;
        @AuraEnabled public List<CollectionsTaskRow> openTasks;
        @AuraEnabled public List<CollectionsTaskRow> completedTasks;
        @AuraEnabled public List<CollectionsAgentLine> agentTrail;
        @AuraEnabled public List<ActionOption> actionOptions;
    }

    public class ActionOption {
        @AuraEnabled public String apiValue;
        @AuraEnabled public String label;
        @AuraEnabled public String actionHint;
    }

    @AuraEnabled(cacheable=true)
    public static List<CollectionsWorkspaceRow> getCollectionsWorkspaceRows(String locationIdFilter) {
        Id locId = parseLocationId(locationIdFilter);
        List<Membership__c> rows;
        if (locId == null) {
            rows = [
                SELECT Id, Name, Tier_Definition__r.Name, Status__c, Risk_Level__c, Dues_Current__c,
                       Collections_Exposure_Amount__c, Current_Monthly_Rate__c,
                       Contact__r.Name, Location__r.Name
                FROM Membership__c
                WHERE
                    Status__c IN ('At_Risk', 'On_Hold', 'Past_Due')
                    OR Risk_Level__c IN ('High', 'Medium')
                    OR Dues_Current__c = FALSE
                    OR (Collections_Exposure_Amount__c != NULL AND Collections_Exposure_Amount__c > 0)
                ORDER BY Collections_Exposure_Amount__c DESC NULLS LAST, LastModifiedDate DESC
                LIMIT 60
            ];
        } else {
            rows = [
                SELECT Id, Name, Tier_Definition__r.Name, Status__c, Risk_Level__c, Dues_Current__c,
                       Collections_Exposure_Amount__c, Current_Monthly_Rate__c,
                       Contact__r.Name, Location__r.Name
                FROM Membership__c
                WHERE
                    Location__c = :locId
                    AND (
                        Status__c IN ('At_Risk', 'On_Hold', 'Past_Due')
                        OR Risk_Level__c IN ('High', 'Medium')
                        OR Dues_Current__c = FALSE
                        OR (Collections_Exposure_Amount__c != NULL AND Collections_Exposure_Amount__c > 0)
                    )
                ORDER BY Collections_Exposure_Amount__c DESC NULLS LAST, LastModifiedDate DESC
                LIMIT 60
            ];
        }

        Set<Id> mids = new Map<Id, Membership__c>(rows).keySet();
        Map<Id, Integer> openCountByMid = countOpenCollTasks(mids);

        List<CollectionsWorkspaceRow> out = new List<CollectionsWorkspaceRow>();
        for (Membership__c m : rows) {
            CollectionsWorkspaceRow r = new CollectionsWorkspaceRow();
            r.membershipId = m.Id;
            r.membershipNumber = m.Name;
            r.memberName = m.Contact__r != null ? m.Contact__r.Name : '';
            r.locationName = m.Location__r != null ? m.Location__r.Name : '';
            r.statusApi = m.Status__c;
            r.statusLabel = friendlyStatus(m.Status__c);
            r.riskLevel = m.Risk_Level__c;
            Decimal exp = resolveExposure(m);
            r.exposureAmount = exp;
            r.exposureLabel = formatMoney(exp);
            r.openTaskCount = openCountByMid.containsKey(m.Id) ? openCountByMid.get(m.Id) : 0;
            r.overdueHint = hintForCollections(m);
            out.add(r);
        }
        return out;
    }

    @AuraEnabled(cacheable=true)
    public static MembershipCollectionsBundle getMembershipCollectionsBundle(Id membershipId) {
        MembershipCollectionsBundle b = new MembershipCollectionsBundle();
        b.openTasks = new List<CollectionsTaskRow>();
        b.completedTasks = new List<CollectionsTaskRow>();
        b.agentTrail = new List<CollectionsAgentLine>();
        b.actionOptions = buildActionOptions();

        if (membershipId == null) {
            return b;
        }

        Membership__c m = [
            SELECT Id, Status__c, Risk_Level__c, Dues_Current__c,
                   Collections_Exposure_Amount__c, Current_Monthly_Rate__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        Decimal exp = resolveExposure(m);
        b.exposureAmount = exp;
        b.exposureLabel = formatMoney(exp);

        String collLike = COLL_TASK_PREFIX + '%';
        for (Task t : [
            SELECT Id, Subject, Owner.Name, ActivityDate, Status, IsClosed, Description,
                   CompletedDateTime, CreatedDate
            FROM Task
            WHERE WhatId = :membershipId AND IsClosed = FALSE AND Subject LIKE :collLike
            ORDER BY ActivityDate ASC NULLS LAST
            LIMIT 50
        ]) {
            b.openTasks.add(toTaskRow(t));
        }

        for (Task t : [
            SELECT Id, Subject, Owner.Name, ActivityDate, Status, IsClosed, Description,
                   CompletedDateTime, CreatedDate
            FROM Task
            WHERE WhatId = :membershipId AND IsClosed = TRUE AND Subject LIKE :collLike
            ORDER BY CompletedDateTime DESC NULLS LAST
            LIMIT 15
        ]) {
            b.completedTasks.add(toTaskRow(t));
        }

        for (Membership_Agent_Log__c log : [
            SELECT Id, Action_Type__c, Summary__c, Severity__c, CreatedDate
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :membershipId AND Agent_Role__c = 'Collections'
            ORDER BY CreatedDate DESC
            LIMIT 15
        ]) {
            CollectionsAgentLine ln = new CollectionsAgentLine();
            ln.id = log.Id;
            ln.actionType = log.Action_Type__c;
            ln.summary = log.Summary__c;
            ln.severity = log.Severity__c;
            ln.whenLabel = log.CreatedDate.format('MMM d, yyyy h:mm a');
            b.agentTrail.add(ln);
        }

        return b;
    }

    /** Seeds exposure + standard open Tasks for demos (at-risk / on-hold path). */
    @AuraEnabled
    public static Map<String, Object> simulateCollectionsQueue(Id membershipId) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }

        Membership__c m = [
            SELECT Id, Status__c, Risk_Level__c, Dues_Current__c, Collections_Exposure_Amount__c,
                   Current_Monthly_Rate__c, Contact__c, Contact__r.Name
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        if (!eligibleForCollectionsUi(m)) {
            throw new AuraHandledException(
                'Collections queue applies when membership is At Risk / On Hold / Past Due, risk is elevated, or dues are not current.'
            );
        }

        Decimal monthlyRate =
            m.Current_Monthly_Rate__c != null ? m.Current_Monthly_Rate__c : Decimal.valueOf('149');
        Decimal exposure =
            m.Collections_Exposure_Amount__c != null
                ? m.Collections_Exposure_Amount__c
                : (monthlyRate * Decimal.valueOf('2.15')).setScale(2);

        update new Membership__c(Id = m.Id, Collections_Exposure_Amount__c = exposure);

        Database.DMLOptions dml = new Database.DMLOptions();
        dml.duplicateRuleHeader.allowSave = true;
        dml.duplicateRuleHeader.runAsCurrentUser = true;

        List<Task> toInsert = new List<Task>{
            new Task(
                Subject = COLL_TASK_PREFIX + ' Verify payment method & billing contact',
                Description =
                    'Demo queue item. Confirm ACH or card on file; update autopay instructions. Exposure ref: $' +
                    String.valueOf(exposure) +
                    '.',
                WhatId = m.Id,
                WhoId = m.Contact__c,
                OwnerId = UserInfo.getUserId(),
                Status = 'Not Started',
                Priority = 'High',
                ActivityDate = Date.today()
            ),
            new Task(
                Subject = COLL_TASK_PREFIX + ' Retention coach — call / SMS within 48h',
                Description =
                    'Prioritize win-back path: payment link, hardship hold, or installment plan. Tie to collections exposure on membership.',
                WhatId = m.Id,
                WhoId = m.Contact__c,
                OwnerId = UserInfo.getUserId(),
                Status = 'Not Started',
                Priority = 'Normal',
                ActivityDate = Date.today().addDays(2)
            )
        };

        Database.insert(toInsert, dml);

        MembershipAutomationService.logAgent(
            membershipId,
            'Collections',
            'Collections queue seeded',
            'Simulated open tasks plus exposure set to ' +
                formatMoney(exposure) +
                '. Next: run staff actions from the Membership Hub panel.',
            'Warning',
            true
        );

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.put('exposure', exposure);
        out.put('tasksCreated', toInsert.size());
        return out;
    }

    @AuraEnabled
    public static Map<String, Object> recordCollectionsStaffAction(Id membershipId, String actionApi) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }
        if (String.isBlank(actionApi)) {
            throw new AuraHandledException('Choose an action.');
        }

        Map<String, String> summaries = collectionActionSummaries();
        if (!summaries.containsKey(actionApi)) {
            throw new AuraHandledException('Unknown collections action.');
        }

        Membership__c m = [SELECT Id, Contact__c FROM Membership__c WHERE Id = :membershipId LIMIT 1];

        String body = summaries.get(actionApi);

        MembershipAutomationService.logAgent(
            membershipId,
            'Collections',
            'Staff action — ' + actionApi.replace('_', ' '),
            body,
            'Warning',
            true
        );

        Database.DMLOptions dml = new Database.DMLOptions();
        dml.duplicateRuleHeader.allowSave = true;
        dml.duplicateRuleHeader.runAsCurrentUser = true;

        Task done = new Task(
            Subject = COLL_TASK_PREFIX + ' Logged · ' + humanActionTitle(actionApi),
            Description = body,
            WhatId = membershipId,
            WhoId = m.Contact__c,
            OwnerId = UserInfo.getUserId(),
            Status = 'Completed',
            Priority = 'Normal',
            ActivityDate = Date.today()
        );
        Database.insert(done, dml);

        Map<String, Object> out = new Map<String, Object>();
        out.put('success', true);
        out.put('taskId', done.Id);
        return out;
    }

    private static Boolean eligibleForCollectionsUi(Membership__c m) {
        if (m.Status__c == 'At_Risk' || m.Status__c == 'On_Hold' || m.Status__c == 'Past_Due') {
            return true;
        }
        if (m.Risk_Level__c == 'High' || m.Risk_Level__c == 'Medium') {
            return true;
        }
        if (m.Dues_Current__c == false) {
            return true;
        }
        if (m.Collections_Exposure_Amount__c != null && m.Collections_Exposure_Amount__c > 0) {
            return true;
        }
        return false;
    }

    private static Map<Id, Integer> countOpenCollTasks(Set<Id> mids) {
        Map<Id, Integer> cnt = new Map<Id, Integer>();
        if (mids.isEmpty()) {
            return cnt;
        }
        for (AggregateResult ar : [
            SELECT WhatId wid, COUNT(Id) c
            FROM Task
            WHERE
                WhatId IN :mids
                AND IsClosed = FALSE
                AND Subject LIKE :(COLL_TASK_PREFIX + '%')
            GROUP BY WhatId
        ]) {
            cnt.put((Id) ar.get('wid'), (Integer) ar.get('c'));
        }
        return cnt;
    }

    private static CollectionsTaskRow toTaskRow(Task t) {
        CollectionsTaskRow row = new CollectionsTaskRow();
        row.taskId = t.Id;
        row.subject = t.Subject;
        row.ownerName = t.Owner != null ? t.Owner.Name : '';
        row.activityDate = t.ActivityDate;
        row.isClosed = t.IsClosed;
        row.statusLabel = t.Status;
        row.completedLabel =
            t.CompletedDateTime != null ? t.CompletedDateTime.format('MMM d, yyyy h:mm a') : '';
        String d = t.Description != null ? t.Description : '';
        row.snippet = d.length() > 180 ? d.substring(0, 177) + '...' : d;
        return row;
    }

    private static Decimal resolveExposure(Membership__c m) {
        if (m.Collections_Exposure_Amount__c != null) {
            return m.Collections_Exposure_Amount__c;
        }
        if (m.Current_Monthly_Rate__c != null) {
            return (m.Current_Monthly_Rate__c * Decimal.valueOf('1.5')).setScale(2);
        }
        return Decimal.valueOf('199.00');
    }

    private static String hintForCollections(Membership__c m) {
        if (m.Status__c == 'On_Hold' || m.Dues_Current__c == false) {
            return 'Access & billing pause';
        }
        if (m.Status__c == 'At_Risk') {
            return 'Engagement & payment watch';
        }
        if (m.Risk_Level__c == 'High') {
            return 'Elevated churn risk';
        }
        return 'Review exposure';
    }

    private static String formatMoney(Decimal amt) {
        if (amt == null) {
            return '—';
        }
        return '$' + String.valueOf(amt.setScale(2));
    }

    private static String friendlyStatus(String api) {
        return api == null ? '' : api.replace('_', ' ');
    }

    private static Id parseLocationId(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        try {
            return Id.valueOf(raw);
        } catch (Exception e) {
            return null;
        }
    }

    private static List<ActionOption> buildActionOptions() {
        List<ActionOption> opts = new List<ActionOption>();
        Map<String, String> m = collectionActionLabels();
        for (String api : m.keySet()) {
            ActionOption o = new ActionOption();
            o.apiValue = api;
            o.label = m.get(api);
            o.actionHint = collectionActionHints().get(api);
            opts.add(o);
        }
        return opts;
    }

    private static Map<String, String> collectionActionLabels() {
        return new Map<String, String>{
            'EMAIL_PAYMENT_REMINDER' => 'Send payment reminder email',
            'SMS_PAY_LINK' => 'SMS secure pay link',
            'CALLBACK_MANAGER' => 'Schedule manager callback',
            'OFFER_PAYMENT_PLAN' => 'Offer installment plan',
            'ESCALATE_FINANCE' => 'Escalate to finance / AR review',
            'WAIVE_LATE_FEE_REVIEW' => 'Request late-fee waiver review'
        };
    }

    private static Map<String, String> collectionActionHints() {
        return new Map<String, String>{
            'EMAIL_PAYMENT_REMINDER' => 'Logged on membership; mirrors dunning templates.',
            'SMS_PAY_LINK' => 'Mobile-first touch with portal deep link.',
            'CALLBACK_MANAGER' => 'Retention desk SLA tracking.',
            'OFFER_PAYMENT_PLAN' => 'Creates workflow for installments.',
            'ESCALATE_FINANCE' => 'Routes to finance for write-off / restructuring.',
            'WAIVE_LATE_FEE_REVIEW' => 'Goodwill adjustment pending approval.'
        };
    }

    private static Map<String, String> collectionActionSummaries() {
        return new Map<String, String>{
            'EMAIL_PAYMENT_REMINDER' => 'Collections sent branded payment reminder with balance snapshot and portal link.',
            'SMS_PAY_LINK' => 'SMS dispatched with PCI-safe pay link and opt-out compliance footer.',
            'CALLBACK_MANAGER' => 'Retention manager assigned; goal to reinstate autopay within 72 hours.',
            'OFFER_PAYMENT_PLAN' => 'Installment proposal drafted — 3-month bridge plan pending member acceptance.',
            'ESCALATE_FINANCE' => 'Finance notified for AR review; exposure aligned to outstanding dues on membership.',
            'WAIVE_LATE_FEE_REVIEW' => 'Fee waiver ticket opened — eligibility tied to tenure and hardship notes.'
        };
    }

    private static String humanActionTitle(String api) {
        Map<String, String> m = collectionActionLabels();
        return m.containsKey(api) ? m.get(api) : api;
    }
}
