/**
 * Shared tier rows for unit tests after Membership.Tier__c moved to Tier_Definition__c lookup.
 */
public class MembershipTierTestFactory {
    public static Map<String, Id> upsertCanonicalTiers() {
        List<Membership_Tier_Definition__c> defs = new List<Membership_Tier_Definition__c>{
            new Membership_Tier_Definition__c(Name = 'Access', Tier_Code__c = 'Access', Sort_Order__c = 10, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Select', Tier_Code__c = 'Select', Sort_Order__c = 20, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Premier', Tier_Code__c = 'Premier', Sort_Order__c = 30, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Corporate', Tier_Code__c = 'Corporate', Sort_Order__c = 40, Active__c = true)
        };
        upsert defs Tier_Code__c;
        Map<String, Id> out = new Map<String, Id>();
        for (Membership_Tier_Definition__c d : defs) {
            out.put(d.Tier_Code__c, d.Id);
        }
        return out;
    }
}
