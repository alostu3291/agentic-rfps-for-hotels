public with sharing class RFPCommandCenterController {

    @AuraEnabled(cacheable=true)
    public static DashboardData getDashboardData() {
        DashboardData data = new DashboardData();

        List<RFP__c> allRfps = [
            SELECT Id, Name, Status__c, Market__c, Priority__c,
                   Account__c, Account__r.Name,
                   Total_Room_Nights__c, Estimated_Revenue__c, Total_Hotels__c,
                   Contract_Start_Date__c, Contract_End_Date__c,
                   RFP_Received_Date__c, CVENT_RFP_ID__c
            FROM RFP__c
            ORDER BY RFP_Received_Date__c DESC
            LIMIT 200
        ];

        data.totalRfps = allRfps.size();
        data.totalRevenue = 0;
        data.totalRoomNights = 0;
        data.totalHotels = 0;

        Map<String, Integer> statusCounts = new Map<String, Integer>();
        Map<String, Decimal> clientRevenue = new Map<String, Decimal>();
        Map<String, String> clientAccountIds = new Map<String, String>();
        List<RfpSummary> rfpList = new List<RfpSummary>();
        List<RfpSummary> renewals = new List<RfpSummary>();

        Date renewalWindow = Date.today().addDays(120);

        for (RFP__c rfp : allRfps) {
            Decimal rev = rfp.Estimated_Revenue__c != null ? rfp.Estimated_Revenue__c : 0;
            Decimal nights = rfp.Total_Room_Nights__c != null ? rfp.Total_Room_Nights__c : 0;
            Decimal hotels = rfp.Total_Hotels__c != null ? rfp.Total_Hotels__c : 0;

            data.totalRevenue += rev;
            data.totalRoomNights += nights;
            data.totalHotels += hotels;

            Integer count = statusCounts.containsKey(rfp.Status__c) ? statusCounts.get(rfp.Status__c) : 0;
            statusCounts.put(rfp.Status__c, count + 1);

            String clientName = rfp.Account__r != null ? rfp.Account__r.Name : 'Unknown';
            Decimal clientRev = clientRevenue.containsKey(clientName) ? clientRevenue.get(clientName) : 0;
            clientRevenue.put(clientName, clientRev + rev);
            if (rfp.Account__c != null) {
                clientAccountIds.put(clientName, rfp.Account__c);
            }

            RfpSummary summary = new RfpSummary();
            summary.id = rfp.Id;
            summary.name = rfp.Name;
            summary.status = rfp.Status__c;
            summary.market = rfp.Market__c;
            summary.clientName = clientName;
            summary.clientId = rfp.Account__c;
            summary.priority = rfp.Priority__c;
            summary.revenue = rev;
            summary.roomNights = nights;
            summary.hotelCount = hotels;
            summary.contractEnd = rfp.Contract_End_Date__c;
            summary.receivedDate = rfp.RFP_Received_Date__c;
            summary.cventId = rfp.CVENT_RFP_ID__c;
            rfpList.add(summary);

            if (rfp.Contract_End_Date__c != null && rfp.Contract_End_Date__c <= renewalWindow && rfp.Contract_End_Date__c >= Date.today()) {
                renewals.add(summary);
            }
        }

        data.statusBreakdown = new List<StatusCount>();
        for (String status : new List<String>{'New', 'AI Classification', 'Under Review', 'Distributed', 'In Negotiation', 'Finalized', 'Signed'}) {
            StatusCount sc = new StatusCount();
            sc.status = status;
            sc.count = statusCounts.containsKey(status) ? statusCounts.get(status) : 0;
            data.statusBreakdown.add(sc);
        }

        data.topClients = new List<ClientSummary>();
        List<String> sortedClients = new List<String>(clientRevenue.keySet());
        for (Integer i = 0; i < sortedClients.size(); i++) {
            for (Integer j = i + 1; j < sortedClients.size(); j++) {
                if (clientRevenue.get(sortedClients[j]) > clientRevenue.get(sortedClients[i])) {
                    String tmp = sortedClients[i];
                    sortedClients[i] = sortedClients[j];
                    sortedClients[j] = tmp;
                }
            }
        }
        for (Integer i = 0; i < Math.min(10, sortedClients.size()); i++) {
            ClientSummary cs = new ClientSummary();
            cs.clientName = sortedClients[i];
            cs.clientId = clientAccountIds.get(sortedClients[i]);
            cs.totalRevenue = clientRevenue.get(sortedClients[i]);
            data.topClients.add(cs);
        }

        Set<Id> rfpIds = new Set<Id>();
        for (RFP__c rfp : allRfps) { rfpIds.add(rfp.Id); }

        Map<Id, List<String>> rfpItemStatuses = new Map<Id, List<String>>();
        for (Hotel_RFP_Line_Item__c item : [
            SELECT Id, RFP__c, Negotiation_Status__c
            FROM Hotel_RFP_Line_Item__c WHERE RFP__c IN :rfpIds
        ]) {
            if (!rfpItemStatuses.containsKey(item.RFP__c)) {
                rfpItemStatuses.put(item.RFP__c, new List<String>());
            }
            rfpItemStatuses.get(item.RFP__c).add(item.Negotiation_Status__c);
        }

        Set<String> respondedStatuses = new Set<String>{'Accepted', 'Amended', 'Rejected', 'Finalized', 'Under Hotel Review'};
        for (RfpSummary s : rfpList) {
            List<String> statuses = rfpItemStatuses.containsKey(s.id) ? rfpItemStatuses.get(s.id) : new List<String>();
            s.totalItems = statuses.size();
            Integer responded = 0;
            Integer accepted = 0;
            Integer rejected = 0;
            Integer amended = 0;
            Integer pending = 0;
            for (String st : statuses) {
                if (respondedStatuses.contains(st)) responded++;
                if (st == 'Accepted' || st == 'Finalized') accepted++;
                else if (st == 'Rejected') rejected++;
                else if (st == 'Amended') amended++;
                else pending++;
            }
            s.respondedItems = responded;
            s.acceptedItems = accepted;
            s.rejectedItems = rejected;
            s.amendedItems = amended;
            s.pendingItems = pending;
            s.progressPercent = s.totalItems > 0 ? Math.round((responded * 100.0) / s.totalItems) : 0;
        }

        data.rfps = rfpList;
        data.upcomingRenewals = renewals;

        return data;
    }

    public class DashboardData {
        @AuraEnabled public Integer totalRfps;
        @AuraEnabled public Decimal totalRevenue;
        @AuraEnabled public Decimal totalRoomNights;
        @AuraEnabled public Decimal totalHotels;
        @AuraEnabled public List<StatusCount> statusBreakdown;
        @AuraEnabled public List<ClientSummary> topClients;
        @AuraEnabled public List<RfpSummary> rfps;
        @AuraEnabled public List<RfpSummary> upcomingRenewals;
    }

    public class StatusCount {
        @AuraEnabled public String status;
        @AuraEnabled public Integer count;
    }

    public class ClientSummary {
        @AuraEnabled public String clientName;
        @AuraEnabled public String clientId;
        @AuraEnabled public Decimal totalRevenue;
    }

    public class RfpSummary {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String status;
        @AuraEnabled public String market;
        @AuraEnabled public String clientName;
        @AuraEnabled public String clientId;
        @AuraEnabled public String priority;
        @AuraEnabled public Decimal revenue;
        @AuraEnabled public Decimal roomNights;
        @AuraEnabled public Decimal hotelCount;
        @AuraEnabled public Date contractEnd;
        @AuraEnabled public Date receivedDate;
        @AuraEnabled public String cventId;
        @AuraEnabled public Integer totalItems;
        @AuraEnabled public Integer respondedItems;
        @AuraEnabled public Integer acceptedItems;
        @AuraEnabled public Integer rejectedItems;
        @AuraEnabled public Integer amendedItems;
        @AuraEnabled public Integer pendingItems;
        @AuraEnabled public Integer progressPercent;
    }
}