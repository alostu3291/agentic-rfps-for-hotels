public with sharing class MembershipInsightService {

    public class LiveInsight {
        @AuraEnabled public String key;
        @AuraEnabled public String agentRole;
        @AuraEnabled public String title;
        @AuraEnabled public String body;
        @AuraEnabled public String severity;
        @AuraEnabled public String conditionLabel;
    }

    @AuraEnabled(cacheable=true)
    public static List<LiveInsight> getLiveInsights(Id membershipId) {
        List<LiveInsight> ordered = new List<LiveInsight>();
        if (membershipId == null) {
            return ordered;
        }

        Membership__c m = [
            SELECT Id, Name, Status__c, Risk_Level__c, Monthly_Visit_Goal__c, Visits_Last_30_Days__c,
                   Last_Participation_Date__c, Start_Date__c, Freeze_Start_Date__c, Freeze_End_Date__c,
                   Employer_Account__c, Employer_Account__r.Name, Promo_Code_Used__c, Engagement_Score__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];

        Decimal goal = m.Monthly_Visit_Goal__c != null && m.Monthly_Visit_Goal__c > 0 ? m.Monthly_Visit_Goal__c : 8;
        Decimal visits = m.Visits_Last_30_Days__c != null ? m.Visits_Last_30_Days__c : 0;

        if (m.Status__c == 'On_Hold') {
            ordered.add(ins('on_hold', 'Collections', 'Access hold — delinquent dues',
                'On hold for non-payment. Physical access is off; mobile and door systems should block until dues are current. Run payment + reinstatement flow.',
                'Critical', 'Status = On Hold'));
        }

        if (m.Status__c == 'Past_Due') {
            ordered.add(ins('past_due', 'Policy_Billing', 'Billing exception',
                'Past due — coordinated hold on physical access until balance resolves. Escalate to finance playbook.',
                'Critical', 'Status = Past Due'));
        }

        if (m.Status__c == 'At_Risk' || m.Risk_Level__c == 'High') {
            ordered.add(ins('at_risk', 'Retention', 'Win-back motion',
                'High churn risk. Run personalized outreach, guest pass, and trainer booking within one week.',
                'Warning', 'Risk / status indicates at-risk'));
        }

        if (m.Last_Participation_Date__c != null) {
            Integer dormant = m.Last_Participation_Date__c.daysBetween(Date.today());
            if (dormant >= 14 && m.Status__c != 'Frozen' && m.Status__c != 'Cancelled' && m.Status__c != 'On_Hold' && m.Status__c != 'Past_Due') {
                ordered.add(ins('dormant', 'Engagement', 'Participation gap',
                    'No logged participation for ' + dormant + ' days. Trigger reactivation SMS and class recommendations.',
                    dormant >= 21 ? 'Warning' : 'Info', 'Last visit ≥ 14 days ago'));
            }
        }

        if (visits < goal * 0.5 && m.Status__c != 'Frozen' && m.Status__c != 'On_Hold' && m.Status__c != 'Past_Due') {
            ordered.add(ins('below_goal', 'Engagement', 'Below monthly cadence',
                'Trailing visits ' + visits.intValue() + ' vs goal ' + goal.intValue() +
                    '. Launch streak recovery and habit prompts.',
                'Warning', 'Visits < 50% of monthly goal'));
        }

        if (m.Status__c == 'Frozen' && m.Freeze_End_Date__c != null) {
            String note = Date.today() <= m.Freeze_End_Date__c
                ? ('Freeze through ' + m.Freeze_End_Date__c.format() + '. Align billing pause with door access.')
                : ('Freeze ended ' + m.Freeze_End_Date__c.format() + '. Ready for reinstatement checklist.');
            ordered.add(ins('freeze', 'Policy_Billing', 'Freeze policy', note, 'Warning', 'Membership frozen'));
        }

        if (m.Status__c == 'Trial' && m.Start_Date__c != null && m.Start_Date__c.daysBetween(Date.today()) >= 10) {
            ordered.add(ins('trial', 'Intake', 'Trial conversion',
                'Trial progress: accelerate conversion offer and payment capture before window closes.',
                'Info', 'Trial tenure ≥ 10 days'));
        }

        if (m.Engagement_Score__c != null && m.Engagement_Score__c >= 85 && m.Status__c == 'Active') {
            ordered.add(ins('champion', 'Growth', 'Champion member',
                'Score ' + m.Engagement_Score__c.intValue() + '% — referral prompt and tier perks eligible.',
                'Success', 'Engagement score ≥ 85'));
        }

        if (m.Employer_Account__c != null) {
            String emp = m.Employer_Account__r != null ? m.Employer_Account__r.Name : 'Sponsor';
            ordered.add(ins('b2b', 'Growth', 'Employer linkage',
                'Sponsor: ' + emp + (String.isBlank(m.Promo_Code_Used__c) ? '.' : (' · Promo ' + m.Promo_Code_Used__c + '.')),
                'Info', 'Employer account on membership'));
        }

        ordered.add(ins('watch', 'System', 'Monitoring',
            'Agents re-evaluate on save; timeline below captures executed actions.',
            'Info', 'Always on'));

        return ordered;
    }

    private static LiveInsight ins(String key, String role, String title, String body, String severity, String condition) {
        LiveInsight x = new LiveInsight();
        x.key = key;
        x.agentRole = role;
        x.title = title;
        x.body = body;
        x.severity = severity;
        x.conditionLabel = condition;
        return x;
    }
}
