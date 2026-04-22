public with sharing class HotelLineItemController {

    @AuraEnabled(cacheable=true)
    public static Hotel_RFP_Line_Item__c getLineItem(Id recordId) {
        return [
            SELECT Id, Name, Hotel_Name__c, Hotel_Brand__c, Hotel_Address__c,
                   Hotel_City__c, Hotel_State__c, Hotel_Country__c, Hotel_Postal_Code__c,
                   Hotel_Phone__c, Hotel_Market__c, Star_Rating__c,
                   CVENT_Property_Code__c, Internal_Hotel_Code__c,
                   Current_Rate__c, Proposed_Rate__c, Last_Year_Rate__c,
                   Estimated_Room_Nights__c, Estimated_Revenue__c,
                   Negotiation_Status__c, Room_Type__c,
                   Deep_Research_Summary__c, Rate_Justification__c,
                   Competitive_Analysis__c, Hotel_Response_Notes__c,
                   Response_Due_Date__c, Rate_Valid_From__c, Rate_Valid_To__c,
                   Min_Night_Commitment__c, Blackout_Dates__c,
                   Cancellation_Policy__c, Last_Room_Availability__c,
                   Amenities_Included__c, Commission_Percentage__c,
                   Early_Departure_Fee__c, No_Show_Policy__c, Payment_Terms__c,
                   RFP__c, RFP__r.Name, RFP__r.Status__c, RFP__r.Account__r.Name, RFP__r.Market__c
            FROM Hotel_RFP_Line_Item__c
            WHERE Id = :recordId
            LIMIT 1
        ];
    }

    @AuraEnabled
    public static Hotel_RFP_Line_Item__c updateNegotiationStatus(Id recordId, String newStatus, String responseNotes) {
        Hotel_RFP_Line_Item__c item = [
            SELECT Id, Negotiation_Status__c, Hotel_Response_Notes__c
            FROM Hotel_RFP_Line_Item__c
            WHERE Id = :recordId
            LIMIT 1
        ];

        item.Negotiation_Status__c = newStatus;
        if (String.isNotBlank(responseNotes)) {
            String timestamp = System.now().format('yyyy-MM-dd HH:mm');
            String existingNotes = item.Hotel_Response_Notes__c != null ? item.Hotel_Response_Notes__c : '';
            item.Hotel_Response_Notes__c = '[' + timestamp + '] Status changed to ' + newStatus + '\n' + responseNotes + '\n\n' + existingNotes;
        }

        update item;
        return getLineItem(recordId);
    }
}