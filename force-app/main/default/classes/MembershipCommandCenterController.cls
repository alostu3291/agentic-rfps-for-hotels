public with sharing class MembershipCommandCenterController {

    public class DashboardData {
        @AuraEnabled public Integer totalMembers;
        @AuraEnabled public Integer activeMembers;
        @AuraEnabled public Decimal avgEngagement;
        @AuraEnabled public Integer atRiskCount;
        @AuraEnabled public Integer frozenCount;
        @AuraEnabled public List<StatusCount> statusBreakdown;
        @AuraEnabled public List<MembershipRow> memberships;
        @AuraEnabled public String activeLocationFilterLabel;
    }

    public class LocationOption {
        @AuraEnabled public String label;
        @AuraEnabled public String value;
        public LocationOption() {}
        public LocationOption(String lbl, String val) {
            label = lbl;
            value = val;
        }
    }

    public class StatusCount {
        @AuraEnabled public String status;
        @AuraEnabled public Integer count;
    }

    public class MembershipRow {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String memberName;
        @AuraEnabled public String tier;
        @AuraEnabled public String status;
        @AuraEnabled public Integer engagementScore;
        @AuraEnabled public Decimal visits30;
        @AuraEnabled public Decimal visitGoal;
        @AuraEnabled public String riskLevel;
        @AuraEnabled public String locationName;
        @AuraEnabled public String statusClass;
        @AuraEnabled public String progressStyle;
    }

    @AuraEnabled(cacheable=true)
    public static List<LocationOption> getLocationFilterOptions() {
        List<LocationOption> opts = new List<LocationOption>();
        opts.add(new LocationOption('All locations', ''));
        for (Location__c loc : [
            SELECT Id, Name
            FROM Location__c
            WHERE Active__c = true
            ORDER BY Sort_Order__c NULLS LAST, Name
        ]) {
            opts.add(new LocationOption(loc.Name, loc.Id));
        }
        return opts;
    }

    @AuraEnabled(cacheable=true)
    public static DashboardData getDashboardData(String locationIdFilter) {
        Id locId = parseLocationId(locationIdFilter);

        DashboardData d = new DashboardData();
        d.statusBreakdown = new List<StatusCount>();
        d.memberships = new List<MembershipRow>();
        if (locId == null) {
            d.activeLocationFilterLabel = 'All locations';
        } else {
            List<Location__c> locRow = [SELECT Name FROM Location__c WHERE Id = :locId LIMIT 1];
            d.activeLocationFilterLabel = locRow.isEmpty() ? 'Location' : locRow[0].Name;
        }

        List<AggregateResult> statusAgg;
        if (locId == null) {
            statusAgg = [
                SELECT Status__c st, COUNT(Id) c
                FROM Membership__c
                GROUP BY Status__c
            ];
        } else {
            statusAgg = [
                SELECT Status__c st, COUNT(Id) c
                FROM Membership__c
                WHERE Location__c = :locId
                GROUP BY Status__c
            ];
        }

        Map<String, Integer> statusMap = new Map<String, Integer>();
        Integer total = 0;
        for (AggregateResult ar : statusAgg) {
            String st = (String) ar.get('st');
            Integer c = (Integer) ar.get('c');
            statusMap.put(st, c);
            total += c;
        }
        d.totalMembers = total;

        List<String> ordered = new List<String>{
            'Prospect', 'Trial', 'Active', 'At_Risk', 'Frozen', 'Past_Due', 'Cancelled', 'Lapsed'
        };
        for (String st : ordered) {
            if (statusMap.containsKey(st)) {
                StatusCount sc = new StatusCount();
                sc.status = friendlyStatus(st);
                sc.count = statusMap.get(st);
                d.statusBreakdown.add(sc);
            }
        }

        d.activeMembers = (statusMap.containsKey('Active') ? statusMap.get('Active') : 0)
            + (statusMap.containsKey('Trial') ? statusMap.get('Trial') : 0)
            + (statusMap.containsKey('At_Risk') ? statusMap.get('At_Risk') : 0);

        d.atRiskCount = statusMap.containsKey('At_Risk') ? statusMap.get('At_Risk') : 0;
        d.frozenCount = statusMap.containsKey('Frozen') ? statusMap.get('Frozen') : 0;

        List<Membership__c> rows;
        if (locId == null) {
            rows = [
                SELECT Id, Name, Tier_Definition__r.Name, Status__c, Engagement_Score__c, Risk_Level__c,
                       Visits_Last_30_Days__c, Monthly_Visit_Goal__c,
                       Contact__r.Name, Location__r.Name
                FROM Membership__c
                ORDER BY LastModifiedDate DESC
                LIMIT 80
            ];
        } else {
            rows = [
                SELECT Id, Name, Tier_Definition__r.Name, Status__c, Engagement_Score__c, Risk_Level__c,
                       Visits_Last_30_Days__c, Monthly_Visit_Goal__c,
                       Contact__r.Name, Location__r.Name
                FROM Membership__c
                WHERE Location__c = :locId
                ORDER BY LastModifiedDate DESC
                LIMIT 80
            ];
        }

        Decimal scoreSum = 0;
        Integer scoreN = 0;
        for (Membership__c m : rows) {
            MembershipRow mr = new MembershipRow();
            mr.id = m.Id;
            mr.name = m.Name;
            mr.memberName = m.Contact__r != null ? m.Contact__r.Name : '';
            mr.tier = m.Tier_Definition__r != null ? m.Tier_Definition__r.Name : '';
            mr.status = friendlyStatus(m.Status__c);
            mr.engagementScore = m.Engagement_Score__c != null ? m.Engagement_Score__c.intValue() : 0;
            mr.visits30 = m.Visits_Last_30_Days__c;
            mr.visitGoal = m.Monthly_Visit_Goal__c;
            mr.riskLevel = m.Risk_Level__c;
            mr.locationName = m.Location__r != null ? m.Location__r.Name : '';
            mr.statusClass = statusClassFor(m.Status__c);
            Integer pct = mr.engagementScore != null ? mr.engagementScore : 0;
            String color = pct >= 80 ? '#059669' : (pct >= 45 ? '#d97706' : '#64748b');
            mr.progressStyle = 'width:' + pct + '%;background:' + color + ';';
            d.memberships.add(mr);
            if (m.Engagement_Score__c != null) {
                scoreSum += m.Engagement_Score__c;
                scoreN++;
            }
        }
        d.avgEngagement = scoreN > 0 ? (scoreSum / scoreN).setScale(0) : 0;

        return d;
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

    private static String friendlyStatus(String api) {
        if (api == null) return '';
        return api.replace('_', ' ');
    }

    private static String statusClassFor(String api) {
        Map<String, String> pillClassByStatus = new Map<String, String>{
            'Prospect' => 'ms-pill ms-pill_neutral',
            'Trial' => 'ms-pill ms-pill_info',
            'Active' => 'ms-pill ms-pill_success',
            'At_Risk' => 'ms-pill ms-pill_warn',
            'Frozen' => 'ms-pill ms-pill_frozen',
            'Past_Due' => 'ms-pill ms-pill_danger',
            'Cancelled' => 'ms-pill ms-pill_muted',
            'Lapsed' => 'ms-pill ms-pill_muted'
        };
        return pillClassByStatus.containsKey(api) ? pillClassByStatus.get(api) : 'ms-pill ms-pill_neutral';
    }

    @AuraEnabled(cacheable=true)
    public static List<Membership_Agent_Log__c> getRecentAgentLogs(Id membershipId) {
        if (membershipId == null) {
            return new List<Membership_Agent_Log__c>();
        }
        return [
            SELECT Id, Agent_Role__c, Action_Type__c, Summary__c, Severity__c, CreatedDate, Is_Simulated__c
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :membershipId
            ORDER BY CreatedDate DESC
            LIMIT 80
        ];
    }
}
