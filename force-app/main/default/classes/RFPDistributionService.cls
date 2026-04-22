public with sharing class RFPDistributionService {

    @AuraEnabled
    public static RFP__c distributeToHotels(Id rfpId) {
        RFP__c rfp = [
            SELECT Id, Status__c FROM RFP__c WHERE Id = :rfpId LIMIT 1
        ];

        Set<String> allowedStatuses = new Set<String>{'AI Classification', 'Under Review'};
        if (!allowedStatuses.contains(rfp.Status__c)) {
            throw new AuraHandledException(
                'RFP must be in "AI Classification" or "Under Review" status to distribute. Current status: ' + rfp.Status__c
            );
        }

        List<Hotel_RFP_Line_Item__c> items = [
            SELECT Id, Negotiation_Status__c, Proposed_Rate__c
            FROM Hotel_RFP_Line_Item__c
            WHERE RFP__c = :rfpId
            AND Negotiation_Status__c IN ('Research Complete', 'Proposed')
        ];

        if (items.isEmpty()) {
            throw new AuraHandledException('No hotel line items are ready for distribution. Items must be in "Research Complete" or "Proposed" status.');
        }

        for (Hotel_RFP_Line_Item__c item : items) {
            if (item.Proposed_Rate__c == null) {
                throw new AuraHandledException('All line items must have a proposed rate before distribution. Please run AI Classification first.');
            }
            item.Negotiation_Status__c = 'Sent to Hotel';
        }
        update items;

        rfp.Status__c = 'Distributed';
        update rfp;

        return RFPAiClassificationService.getRfpWithDetails(rfpId);
    }

    @AuraEnabled(cacheable=true)
    public static List<Hotel_RFP_Line_Item__c> getLineItemsSummary(Id rfpId) {
        if (rfpId == null) return new List<Hotel_RFP_Line_Item__c>();
        return [
            SELECT Id, Name, Hotel_Name__c, Hotel_Brand__c, Hotel_Market__c,
                   Negotiation_Status__c, Proposed_Rate__c, Current_Rate__c,
                   Estimated_Room_Nights__c, Estimated_Revenue__c, Star_Rating__c
            FROM Hotel_RFP_Line_Item__c
            WHERE RFP__c = :rfpId
            ORDER BY Hotel_Name__c
        ];
    }
}