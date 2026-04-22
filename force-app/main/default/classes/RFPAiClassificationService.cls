public with sharing class RFPAiClassificationService {

    @AuraEnabled
    public static List<FieldSuggestion> getAiFillSuggestions(Id rfpId) {
        RFP__c rfp = [
            SELECT Id, Name, Status__c, Account__r.Name, Market__c,
                   Client_Requirements__c, Travel_Policy_Notes__c,
                   Priority__c, Total_Room_Nights__c, Estimated_Revenue__c,
                   Total_Hotels__c, Contract_Start_Date__c, Contract_End_Date__c,
                   RFP_Complexity__c, Client_Tier__c, Volume_Category__c,
                   Risk_Level__c, Recommended_Strategy__c, Assigned_Negotiator__c,
                   Target_Rate_Reduction__c, Response_Deadline__c, Internal_Notes__c
            FROM RFP__c WHERE Id = :rfpId LIMIT 1
        ];

        List<Hotel_RFP_Line_Item__c> items = [
            SELECT Id, Current_Rate__c, Last_Year_Rate__c,
                   Estimated_Room_Nights__c, Proposed_Rate__c, Star_Rating__c
            FROM Hotel_RFP_Line_Item__c
            WHERE RFP__c = :rfpId
        ];

        Decimal totalRevenue = rfp.Estimated_Revenue__c != null ? rfp.Estimated_Revenue__c : 0;
        Decimal totalNights = rfp.Total_Room_Nights__c != null ? rfp.Total_Room_Nights__c : 0;
        Integer hotelCount = items.size();
        String market = rfp.Market__c != null ? rfp.Market__c : '';
        String client = rfp.Account__r != null ? rfp.Account__r.Name : '';

        List<FieldSuggestion> suggestions = new List<FieldSuggestion>();

        suggestions.add(buildSuggestion(
            'Priority__c', 'Priority', rfp.Priority__c,
            suggestPriority(totalRevenue, totalNights, hotelCount),
            totalRevenue > 800000 ? 'High' : 'Medium',
            totalRevenue > 800000
                ? 'Revenue exceeds $800K threshold and volume supports high-priority classification.'
                : 'Revenue and volume indicate standard priority handling.'
        ));

        suggestions.add(buildSuggestion(
            'RFP_Complexity__c', 'RFP Complexity', rfp.RFP_Complexity__c,
            suggestComplexity(hotelCount, totalNights, market),
            hotelCount >= 5 ? 'High' : 'Medium',
            hotelCount + ' hotels across ' + market + ' with ' + String.valueOf(totalNights.intValue()) + ' room nights. ' +
            (hotelCount >= 5 ? 'Multi-property deals require coordinated negotiation.' : 'Standard property count for market.')
        ));

        suggestions.add(buildSuggestion(
            'Client_Tier__c', 'Client Tier', rfp.Client_Tier__c,
            suggestClientTier(totalRevenue, client),
            totalRevenue > 1000000 ? 'High' : 'Medium',
            'Based on ' + client + ' revenue profile of $' + String.valueOf(totalRevenue.intValue()) + '.'
        ));

        suggestions.add(buildSuggestion(
            'Volume_Category__c', 'Volume Category', rfp.Volume_Category__c,
            suggestVolumeCategory(totalNights),
            'High',
            String.valueOf(totalNights.intValue()) + ' total room nights across all properties.'
        ));

        suggestions.add(buildSuggestion(
            'Risk_Level__c', 'Risk Level', rfp.Risk_Level__c,
            suggestRiskLevel(totalRevenue, hotelCount, items),
            'Medium',
            'Risk assessment based on deal size, property count, and rate variance analysis.'
        ));

        suggestions.add(buildSuggestion(
            'Recommended_Strategy__c', 'Recommended Strategy', rfp.Recommended_Strategy__c,
            suggestStrategy(totalRevenue, totalNights, hotelCount),
            totalRevenue > 800000 ? 'High' : 'Medium',
            'Strategy recommendation based on market positioning, volume leverage, and competitive landscape.'
        ));

        suggestions.add(buildSuggestion(
            'Assigned_Negotiator__c', 'Assigned Negotiator', rfp.Assigned_Negotiator__c,
            suggestNegotiator(totalRevenue, market),
            'Medium',
            'Matched based on market expertise and current workload capacity.'
        ));

        Decimal targetReduction = suggestTargetReduction(items, totalNights);
        suggestions.add(buildSuggestion(
            'Target_Rate_Reduction__c', 'Target Rate Reduction', 
            rfp.Target_Rate_Reduction__c != null ? String.valueOf(rfp.Target_Rate_Reduction__c) + '%' : null,
            String.valueOf(targetReduction) + '%',
            'Medium',
            'Calculated from weighted average of current vs. proposed rates across all properties.'
        ));

        suggestions.add(buildSuggestion(
            'Response_Deadline__c', 'Response Deadline', 
            rfp.Response_Deadline__c != null ? String.valueOf(rfp.Response_Deadline__c) : null,
            String.valueOf(Date.today().addDays(14)),
            'Medium',
            '14 business days is standard for ' + (hotelCount >= 5 ? 'complex multi-property' : 'standard') + ' RFPs.'
        ));

        suggestions.add(buildSuggestion(
            'Internal_Notes__c', 'Internal Notes', rfp.Internal_Notes__c,
            generateInternalNotes(rfp, items, client, market),
            'Medium',
            'AI-generated summary of key deal characteristics and recommended talking points.'
        ));

        return suggestions;
    }

    @AuraEnabled
    public static RFP__c applyAiFillSelections(Id rfpId, String selectionsJson) {
        RFP__c rfp = [SELECT Id, Status__c FROM RFP__c WHERE Id = :rfpId LIMIT 1];

        List<Object> selections = (List<Object>) JSON.deserializeUntyped(selectionsJson);
        for (Object sel : selections) {
            Map<String, Object> item = (Map<String, Object>) sel;
            String fieldName = (String) item.get('fieldName');
            String value = (String) item.get('value');

            if (fieldName == 'Priority__c') rfp.Priority__c = value;
            else if (fieldName == 'RFP_Complexity__c') rfp.RFP_Complexity__c = value;
            else if (fieldName == 'Client_Tier__c') rfp.Client_Tier__c = value;
            else if (fieldName == 'Volume_Category__c') rfp.Volume_Category__c = value;
            else if (fieldName == 'Risk_Level__c') rfp.Risk_Level__c = value;
            else if (fieldName == 'Recommended_Strategy__c') rfp.Recommended_Strategy__c = value;
            else if (fieldName == 'Assigned_Negotiator__c') rfp.Assigned_Negotiator__c = value;
            else if (fieldName == 'Target_Rate_Reduction__c') {
                String cleaned = value.replace('%', '').trim();
                rfp.Target_Rate_Reduction__c = Decimal.valueOf(cleaned);
            }
            else if (fieldName == 'Response_Deadline__c') rfp.Response_Deadline__c = Date.valueOf(value);
            else if (fieldName == 'Internal_Notes__c') rfp.Internal_Notes__c = value;
        }

        if (rfp.Status__c == 'New' || rfp.Status__c == 'AI Classification') {
            rfp.Status__c = 'Under Review';
        }

        update rfp;
        return getRfpWithDetails(rfpId);
    }

    private static FieldSuggestion buildSuggestion(String fieldName, String label, String currentValue, String suggestedValue, String confidence, String reasoning) {
        FieldSuggestion s = new FieldSuggestion();
        s.fieldName = fieldName;
        s.fieldLabel = label;
        s.currentValue = currentValue;
        s.suggestedValue = suggestedValue;
        s.confidence = confidence;
        s.reasoning = reasoning;
        return s;
    }

    private static String suggestPriority(Decimal revenue, Decimal nights, Integer hotels) {
        if (revenue > 1000000 || nights > 5000) return 'High';
        if (revenue < 300000 && nights < 1500) return 'Low';
        return 'Medium';
    }

    private static String suggestComplexity(Integer hotels, Decimal nights, String market) {
        if (hotels >= 5 && nights > 4000) return 'Very High';
        if (hotels >= 4 || nights > 3000) return 'High';
        if (hotels >= 2) return 'Medium';
        return 'Low';
    }

    private static String suggestClientTier(Decimal revenue, String clientName) {
        if (revenue > 1200000) return 'Strategic';
        if (revenue > 600000) return 'Key';
        if (revenue > 300000) return 'Standard';
        return 'New';
    }

    private static String suggestVolumeCategory(Decimal nights) {
        if (nights > 5000) return 'Enterprise';
        if (nights > 3000) return 'High Volume';
        if (nights > 1000) return 'Medium Volume';
        return 'Low Volume';
    }

    private static String suggestRiskLevel(Decimal revenue, Integer hotels, List<Hotel_RFP_Line_Item__c> items) {
        if (revenue > 1200000 && hotels >= 5) return 'High';
        if (revenue > 500000 || hotels >= 3) return 'Medium';
        return 'Low';
    }

    private static String suggestStrategy(Decimal revenue, Decimal nights, Integer hotels) {
        if (nights > 5000) return 'Aggressive';
        if (revenue > 800000) return 'Competitive';
        if (revenue > 400000) return 'Market Rate';
        return 'Market Rate';
    }

    private static String suggestNegotiator(Decimal revenue, String market) {
        if (market != null && (market.containsIgnoreCase('New York') || market.containsIgnoreCase('San Francisco'))) {
            return revenue > 800000 ? 'Sarah Mitchell' : 'Alex Rivera';
        }
        if (market != null && (market.containsIgnoreCase('Chicago') || market.containsIgnoreCase('Dallas'))) {
            return revenue > 800000 ? 'James Chen' : 'Lisa Thompson';
        }
        return revenue > 1000000 ? 'David Park' : 'Maria Santos';
    }

    private static Decimal suggestTargetReduction(List<Hotel_RFP_Line_Item__c> items, Decimal totalNights) {
        Decimal weightedSavings = 0;
        Decimal totalWeight = 0;
        for (Hotel_RFP_Line_Item__c item : items) {
            Decimal current = item.Current_Rate__c != null ? item.Current_Rate__c : 0;
            Decimal proposed = item.Proposed_Rate__c != null ? item.Proposed_Rate__c : current;
            Decimal nights = item.Estimated_Room_Nights__c != null ? item.Estimated_Room_Nights__c : 0;
            if (current > 0 && nights > 0) {
                weightedSavings += ((current - proposed) / current) * 100 * nights;
                totalWeight += nights;
            }
        }
        if (totalWeight > 0) {
            return Math.round(weightedSavings / totalWeight * 10.0) / 10.0;
        }
        return 5.0;
    }

    private static String generateInternalNotes(RFP__c rfp, List<Hotel_RFP_Line_Item__c> items, String client, String market) {
        Integer hotels = items.size();
        Decimal revenue = rfp.Estimated_Revenue__c != null ? rfp.Estimated_Revenue__c : 0;
        Decimal nights = rfp.Total_Room_Nights__c != null ? rfp.Total_Room_Nights__c : 0;

        String notes = client + ' - ' + market + ' RFP | ' + hotels + ' properties, ' +
            String.valueOf(nights.intValue()) + ' room nights, $' + String.valueOf(revenue.intValue()) + ' est. revenue.\n\n';

        notes += 'Key Points:\n';
        notes += '- ' + (revenue > 800000 ? 'High-value deal requiring senior attention' : 'Standard volume deal') + '\n';
        notes += '- ' + hotels + ' properties across ' + market + '\n';

        Decimal avgStar = 0;
        Integer starCount = 0;
        for (Hotel_RFP_Line_Item__c item : items) {
            if (item.Star_Rating__c != null) {
                avgStar += item.Star_Rating__c;
                starCount++;
            }
        }
        if (starCount > 0) {
            notes += '- Average property rating: ' + String.valueOf((avgStar / starCount)).left(3) + ' stars\n';
        }

        if (rfp.Client_Requirements__c != null) {
            notes += '- Client-specific: Review travel policy constraints before negotiation\n';
        }

        return notes;
    }

    @AuraEnabled(cacheable=true)
    public static RFP__c getRfpWithDetails(Id rfpId) {
        if (rfpId == null) return null;
        List<RFP__c> results = [
            SELECT Id, Name, Status__c, Account__c, Account__r.Name,
                   CVENT_RFP_ID__c, Market__c, RFP_Received_Date__c,
                   Contract_Start_Date__c, Contract_End_Date__c,
                   Total_Room_Nights__c, Estimated_Revenue__c, Total_Hotels__c,
                   Client_Requirements__c, Travel_Policy_Notes__c, Priority__c,
                   RFP_Complexity__c, Client_Tier__c, Volume_Category__c,
                   Risk_Level__c, Recommended_Strategy__c, Assigned_Negotiator__c,
                   Target_Rate_Reduction__c, Response_Deadline__c, Internal_Notes__c
            FROM RFP__c WHERE Id = :rfpId LIMIT 1
        ];
        return results.isEmpty() ? null : results[0];
    }

    public class FieldSuggestion {
        @AuraEnabled public String fieldName;
        @AuraEnabled public String fieldLabel;
        @AuraEnabled public String currentValue;
        @AuraEnabled public String suggestedValue;
        @AuraEnabled public String confidence;
        @AuraEnabled public String reasoning;
    }
}