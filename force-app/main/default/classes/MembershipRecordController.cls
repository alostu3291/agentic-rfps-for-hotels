public with sharing class MembershipRecordController {

    public class MemberProfile {
        @AuraEnabled public String membershipId;
        @AuraEnabled public String membershipNumber;
        @AuraEnabled public String contactId;
        @AuraEnabled public String contactName;
        @AuraEnabled public String email;
        @AuraEnabled public String phone;
        @AuraEnabled public String mailingCity;
        @AuraEnabled public String photoUrl;
        @AuraEnabled public String tier;
        @AuraEnabled public String statusApi;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public Integer engagementScore;
        @AuraEnabled public String riskLevel;
        @AuraEnabled public String locationName;
        @AuraEnabled public String memberSinceLabel;
        @AuraEnabled public Decimal visits30;
        @AuraEnabled public Decimal visitGoal;
        @AuraEnabled public String promoCode;
        @AuraEnabled public Boolean duesCurrent;
        @AuraEnabled public String lastCollectionsEmailLabel;
        /** Display label for monthly dues (USD demo format). */
        @AuraEnabled public String currentMonthlyRateLabel;
        /** Estimated collections exposure (lost / at-risk revenue) — demo currency. */
        @AuraEnabled public String collectionsExposureLabel;
        @AuraEnabled public Decimal collectionsExposureAmount;
    }

    public class MemberStats {
        @AuraEnabled public Integer activityCount30d;
        @AuraEnabled public Integer totalParticipationEvents;
        @AuraEnabled public String lastActivityLabel;
    }

    public class ActivityRow {
        @AuraEnabled public String id;
        @AuraEnabled public String whenLabel;
        @AuraEnabled public String sourceApi;
        @AuraEnabled public String sourceLabel;
        @AuraEnabled public String categoryLabel;
        @AuraEnabled public String detail;
        @AuraEnabled public String iconName;
    }

    public class AgentSignal {
        @AuraEnabled public String id;
        @AuraEnabled public String role;
        @AuraEnabled public String actionType;
        @AuraEnabled public String summary;
        @AuraEnabled public String severity;
        @AuraEnabled public String whenLabel;
        @AuraEnabled public Boolean simulated;
    }

    public class Member360Payload {
        @AuraEnabled public MemberProfile profile;
        @AuraEnabled public MemberStats stats;
        @AuraEnabled public List<ActivityRow> activities;
        @AuraEnabled public List<AgentSignal> agentSignals;
        @AuraEnabled public List<Membership_Agent_Log__c> agentLogs;
    }

    @AuraEnabled(cacheable=true)
    public static Member360Payload getMember360(Id membershipId) {
        if (membershipId == null) {
            throw new AuraHandledException('Membership id is required.');
        }

        List<Membership__c> rows = [
            SELECT Id, Name, Tier_Definition__r.Name, Tier_Definition__r.Tier_Code__c, Status__c, Engagement_Score__c, Risk_Level__c,
                   Start_Date__c, Visits_Last_30_Days__c, Monthly_Visit_Goal__c,
                   Promo_Code_Used__c, Dues_Current__c, Last_Collections_Email_Sent__c,
                   Current_Monthly_Rate__c, Collections_Exposure_Amount__c,
                   Location__r.Name,
                   Contact__r.Id, Contact__r.Name, Contact__r.Email, Contact__r.Phone,
                   Contact__r.MailingCity, Contact__r.PhotoUrl, Contact__r.Demo_Photo_URL__c
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('Membership not found.');
        }
        Membership__c m = rows[0];

        MemberProfile p = new MemberProfile();
        p.membershipId = m.Id;
        p.membershipNumber = m.Name;
        p.contactId = m.Contact__r != null ? m.Contact__r.Id : null;
        p.contactName = m.Contact__r != null ? m.Contact__r.Name : '';
        p.email = m.Contact__r != null ? m.Contact__r.Email : '';
        p.phone = m.Contact__r != null ? m.Contact__r.Phone : '';
        p.mailingCity = m.Contact__r != null ? m.Contact__r.MailingCity : '';
        if (m.Contact__r != null) {
            if (String.isNotBlank(m.Contact__r.PhotoUrl)) {
                p.photoUrl = m.Contact__r.PhotoUrl;
            } else if (String.isNotBlank(m.Contact__r.Demo_Photo_URL__c)) {
                p.photoUrl = sanitizeDemoPortraitUrl(m.Contact__r.Demo_Photo_URL__c);
            } else {
                p.photoUrl = null;
            }
        } else {
            p.photoUrl = null;
        }
        p.tier = m.Tier_Definition__r != null ? m.Tier_Definition__r.Name : '';
        p.statusApi = m.Status__c;
        p.statusLabel = friendlyStatus(m.Status__c);
        p.engagementScore = m.Engagement_Score__c != null ? m.Engagement_Score__c.intValue() : 0;
        p.riskLevel = m.Risk_Level__c;
        p.locationName = m.Location__r != null ? m.Location__r.Name : '';
        p.memberSinceLabel = m.Start_Date__c != null ? formatDate(m.Start_Date__c) : '';
        p.visits30 = m.Visits_Last_30_Days__c;
        p.visitGoal = m.Monthly_Visit_Goal__c;
        p.promoCode = m.Promo_Code_Used__c;
        p.duesCurrent = m.Dues_Current__c != false;
        p.lastCollectionsEmailLabel =
            m.Last_Collections_Email_Sent__c != null ? m.Last_Collections_Email_Sent__c.format('MMM d, yyyy h:mm a') : '';
        p.currentMonthlyRateLabel =
            m.Current_Monthly_Rate__c != null ? '$' + String.valueOf(m.Current_Monthly_Rate__c.setScale(2)) + '/mo' : '';

        p.collectionsExposureAmount = m.Collections_Exposure_Amount__c;
        p.collectionsExposureLabel =
            m.Collections_Exposure_Amount__c != null
                ? '$' + String.valueOf(m.Collections_Exposure_Amount__c.setScale(2))
                : '';

        Datetime since30 = Datetime.now().addDays(-30);
        Integer cnt30 = [
            SELECT COUNT()
            FROM Participation_Event__c
            WHERE Membership__c = :membershipId AND Event_DateTime__c >= :since30
        ];
        Integer totalEv = [SELECT COUNT() FROM Participation_Event__c WHERE Membership__c = :membershipId];

        Datetime lastDt;
        List<Participation_Event__c> lastOne = [
            SELECT Event_DateTime__c
            FROM Participation_Event__c
            WHERE Membership__c = :membershipId
            ORDER BY Event_DateTime__c DESC
            LIMIT 1
        ];
        if (!lastOne.isEmpty()) {
            lastDt = lastOne[0].Event_DateTime__c;
        }

        MemberStats s = new MemberStats();
        s.activityCount30d = cnt30;
        s.totalParticipationEvents = totalEv;
        s.lastActivityLabel = lastDt != null ? lastDt.format('MMM d, yyyy h:mm a') : 'No activity yet';

        List<Participation_Event__c> evs = [
            SELECT Id, Event_DateTime__c, Participation_Source__c, Source_Detail__c
            FROM Participation_Event__c
            WHERE Membership__c = :membershipId
            ORDER BY Event_DateTime__c DESC
            LIMIT 60
        ];

        List<ActivityRow> actRows = new List<ActivityRow>();
        for (Participation_Event__c e : evs) {
            ActivityRow ar = new ActivityRow();
            ar.id = e.Id;
            ar.whenLabel = e.Event_DateTime__c != null ? e.Event_DateTime__c.format('MMM d, yyyy · h:mm a') : '';
            ar.sourceApi = e.Participation_Source__c;
            ar.sourceLabel = sourceLabel(e.Participation_Source__c);
            ar.categoryLabel = deriveActivityCategory(e.Participation_Source__c, e.Source_Detail__c);
            ar.detail = e.Source_Detail__c;
            ar.iconName = iconForCategory(ar.categoryLabel);
            actRows.add(ar);
        }

        List<Membership_Agent_Log__c> logs = [
            SELECT Id, Agent_Role__c, Action_Type__c, Summary__c, Severity__c, CreatedDate, Is_Simulated__c
            FROM Membership_Agent_Log__c
            WHERE Membership__c = :membershipId
            ORDER BY CreatedDate DESC
            LIMIT 40
        ];

        List<AgentSignal> signals = new List<AgentSignal>();
        Integer cap = Math.min(8, logs.size());
        for (Integer i = 0; i < cap; i++) {
            Membership_Agent_Log__c L = logs[i];
            AgentSignal sig = new AgentSignal();
            sig.id = L.Id;
            sig.role = L.Agent_Role__c;
            sig.actionType = L.Action_Type__c;
            sig.summary = abbreviate(L.Summary__c, 120);
            sig.severity = L.Severity__c;
            sig.whenLabel = L.CreatedDate != null ? L.CreatedDate.format('MMM d h:mm a') : '';
            sig.simulated = L.Is_Simulated__c == true;
            signals.add(sig);
        }

        Member360Payload out = new Member360Payload();
        out.profile = p;
        out.stats = s;
        out.activities = actRows;
        out.agentSignals = signals;
        out.agentLogs = logs;
        return out;
    }

    private static String abbreviate(String s, Integer maxLen) {
        if (String.isBlank(s)) return '';
        if (s.length() <= maxLen) return s;
        return s.substring(0, maxLen - 1) + '…';
    }

    private static String friendlyStatus(String api) {
        if (api == null) return '';
        return api.replace('_', ' ');
    }

    private static String formatDate(Date d) {
        Datetime dt = Datetime.newInstance(d.year(), d.month(), d.day());
        return dt.format('MMM d, yyyy');
    }

    private static String sourceLabel(String api) {
        if (api == null) return '';
        Map<String, String> m = new Map<String, String>{
            'Access_Control_Scan' => 'Access control',
            'Front_Desk_Kiosk' => 'Front desk',
            'Mobile_App_Check_In' => 'Mobile app',
            'Staff_Manual_Entry' => 'Staff entry',
            'Website_Class_Booking' => 'Web booking',
            'Wearable_Or_Partner_API' => 'Partner / wearable',
            'CRM_Bulk_Import' => 'Import',
            'Demo_Simulator' => 'Demo'
        };
        return m.containsKey(api) ? m.get(api) : api.replace('_', ' ');
    }

    /**
     * Derive a human activity lane (classes, golf, stays, check-ins) from source + free-text detail.
     */
    private static String deriveActivityCategory(String source, String detail) {
        String d = detail != null ? detail.toLowerCase() : '';
        if (d.contains('golf')) return 'Golf';
        if (d.contains('hotel') || d.contains('stay') || d.contains('resort')) return 'Hotel stay';
        if (d.contains('tennis') || d.contains('pickleball')) return 'Court sports';
        if (d.contains('swim') || d.contains('pool') || d.contains('aquatic')) return 'Aquatics';
        if (d.contains('spin') || d.contains('hiit') || d.contains('yoga') || d.contains('pilates') || d.contains('class')) {
            return 'Class / training';
        }
        if (source == 'Website_Class_Booking') return 'Class / session';
        if (source == 'Mobile_App_Check_In' || source == 'Access_Control_Scan' || source == 'Front_Desk_Kiosk') {
            return 'Club check-in';
        }
        if (source == 'Staff_Manual_Entry') return 'Staff-logged activity';
        if (source == 'Wearable_Or_Partner_API') return 'Partner sync';
        return 'Activity';
    }

    private static String iconForCategory(String category) {
        if (category == null) return 'utility:touchscreen';
        if (category.contains('Golf')) return 'utility:topic';
        if (category.contains('Hotel')) return 'utility:home';
        if (category.contains('Court')) return 'utility:priority';
        if (category.contains('Aquatics')) return 'utility:water';
        if (category.contains('Class')) return 'utility:knowledge_base';
        if (category.contains('check-in')) return 'utility:location';
        if (category.contains('Partner')) return 'utility:connected_apps';
        return 'utility:steps';
    }

    /**
     * Demo_Photo_URL__c is a Url(255) field; static resource paths from PageReference can include Aura query noise.
     * Strip the query string so img src stays under 255 chars and loads in LEX.
     */
    private static String sanitizeDemoPortraitUrl(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        String u = raw.trim();
        Integer qi = u.indexOf('?');
        if (qi > 0) {
            u = u.substring(0, qi);
        }
        return u.length() > 255 ? u.substring(0, 255) : u;
    }
}
