/**
 * Catalog reads run without sharing so all Hub users who have object + class access see the same
 * seeded catalog rows (seed runs without sharing; owners may differ). Not cacheable so UI refreshes
 * after Seed Demo without stale empty payloads.
 */
public without sharing class MembershipAdminController {

    public class BenefitDto {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String category;
        @AuraEnabled public String summary;
        @AuraEnabled public Decimal sortOrder;
    }

    public class PromoDto {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String promoCode;
        @AuraEnabled public Decimal discountPercent;
        @AuraEnabled public String agentRole;
        @AuraEnabled public String summary;
        @AuraEnabled public Boolean active;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String endDateLabel;
    }

    public class TierInfoDto {
        @AuraEnabled public Id id;
        @AuraEnabled public String tierCode;
        @AuraEnabled public String name;
        @AuraEnabled public Decimal sortOrder;
        @AuraEnabled public Boolean active;
        @AuraEnabled public String description;
    }

    public class LocationPricingRowDto {
        @AuraEnabled public Id locationId;
        @AuraEnabled public String locationName;
        @AuraEnabled public Map<String, Decimal> rateByTier;
        @AuraEnabled public Map<String, String> scopeByTier;
    }

    public class AdminConsolePayload {
        /** Ordered tier codes — keys for tierBenefitIncluded and pricing maps. */
        @AuraEnabled public List<String> tiers;
        @AuraEnabled public List<TierInfoDto> tierDefinitions;
        @AuraEnabled public List<BenefitDto> benefits;
        @AuraEnabled public Map<String, Map<String, Boolean>> tierBenefitIncluded;
        @AuraEnabled public List<LocationPricingRowDto> pricingGrid;
        @AuraEnabled public List<PromoDto> promotions;
    }

    @AuraEnabled
    public static AdminConsolePayload loadAdminConsole() {
        AdminConsolePayload out = new AdminConsolePayload();

        List<Membership_Tier_Definition__c> tierDefs = [
            SELECT Id, Name, Tier_Code__c, Sort_Order__c, Active__c, Description__c
            FROM Membership_Tier_Definition__c
            ORDER BY Sort_Order__c NULLS LAST, Name
        ];

        List<String> tierCodes = new List<String>();
        List<TierInfoDto> infoList = new List<TierInfoDto>();
        for (Membership_Tier_Definition__c td : tierDefs) {
            tierCodes.add(td.Tier_Code__c);
            TierInfoDto ti = new TierInfoDto();
            ti.id = td.Id;
            ti.tierCode = td.Tier_Code__c;
            ti.name = td.Name;
            ti.sortOrder = td.Sort_Order__c;
            ti.active = td.Active__c == true;
            ti.description = td.Description__c;
            infoList.add(ti);
        }
        out.tiers = tierCodes;
        out.tierDefinitions = infoList;

        List<Benefit_Definition__c> benefitRows = [
            SELECT Id, Name, Category__c, Summary__c, Sort_Order__c
            FROM Benefit_Definition__c
            ORDER BY Sort_Order__c NULLS LAST, Name
        ];

        List<BenefitDto> bdto = new List<BenefitDto>();
        for (Benefit_Definition__c b : benefitRows) {
            BenefitDto d = new BenefitDto();
            d.id = b.Id;
            d.name = b.Name;
            d.category = b.Category__c;
            d.summary = b.Summary__c;
            d.sortOrder = b.Sort_Order__c;
            bdto.add(d);
        }
        out.benefits = bdto;

        Map<String, Map<String, Boolean>> matrix = new Map<String, Map<String, Boolean>>();
        for (String t : tierCodes) {
            matrix.put(t, new Map<String, Boolean>());
            for (BenefitDto d : bdto) {
                matrix.get(t).put(String.valueOf(d.id), false);
            }
        }

        List<Membership_Tier_Benefit__c> links = [
            SELECT Benefit_Definition__c, Tier_Definition__r.Tier_Code__c
            FROM Membership_Tier_Benefit__c
        ];
        for (Membership_Tier_Benefit__c row : links) {
            String tier = row.Tier_Definition__r != null ? row.Tier_Definition__r.Tier_Code__c : null;
            Id bid = row.Benefit_Definition__c;
            if (tier != null && matrix.containsKey(tier) && bid != null) {
                Map<String, Boolean> tierRow = matrix.get(tier);
                String bkey = String.valueOf(bid);
                if (tierRow.containsKey(bkey)) {
                    tierRow.put(bkey, true);
                }
            }
        }
        out.tierBenefitIncluded = matrix;

        List<Location__c> locRows = [
            SELECT Id, Name
            FROM Location__c
            ORDER BY Sort_Order__c NULLS LAST, Name
            LIMIT 24
        ];

        Map<String, Location_Access_Price__c> lapKey = new Map<String, Location_Access_Price__c>();
        if (!locRows.isEmpty()) {
            Set<Id> locIds = new Set<Id>();
            for (Location__c L : locRows) {
                locIds.add(L.Id);
            }
            for (Location_Access_Price__c lap : [
                SELECT Location__c, Tier_Definition__r.Tier_Code__c, Monthly_Rate__c, Access_Scope__c
                FROM Location_Access_Price__c
                WHERE Location__c IN :locIds
            ]) {
                String code = lap.Tier_Definition__r != null ? lap.Tier_Definition__r.Tier_Code__c : null;
                if (code != null) {
                    String k = String.valueOf(lap.Location__c) + '|' + code;
                    lapKey.put(k, lap);
                }
            }
        }

        List<LocationPricingRowDto> grid = new List<LocationPricingRowDto>();
        for (Location__c loc : locRows) {
            LocationPricingRowDto row = new LocationPricingRowDto();
            row.locationId = loc.Id;
            row.locationName = loc.Name;
            row.rateByTier = new Map<String, Decimal>();
            row.scopeByTier = new Map<String, String>();
            for (String tier : tierCodes) {
                Location_Access_Price__c lap = lapKey.get(String.valueOf(loc.Id) + '|' + tier);
                if (lap != null) {
                    row.rateByTier.put(tier, lap.Monthly_Rate__c);
                    row.scopeByTier.put(tier, friendlyScope(lap.Access_Scope__c));
                } else {
                    row.rateByTier.put(tier, null);
                    row.scopeByTier.put(tier, '');
                }
            }
            grid.add(row);
        }
        out.pricingGrid = grid;

        List<Promotion_Campaign__c> promos = [
            SELECT Id, Name, Promo_Code__c, Discount_Percent__c, Primary_Agent_Role__c, Campaign_Summary__c, Active__c, End_Date__c
            FROM Promotion_Campaign__c
            ORDER BY Active__c DESC, End_Date__c DESC NULLS LAST, Name
            LIMIT 50
        ];

        List<PromoDto> plist = new List<PromoDto>();
        for (Promotion_Campaign__c p : promos) {
            PromoDto pd = new PromoDto();
            pd.id = p.Id;
            pd.name = p.Name;
            pd.promoCode = p.Promo_Code__c;
            pd.discountPercent = p.Discount_Percent__c;
            pd.agentRole = p.Primary_Agent_Role__c;
            pd.summary = p.Campaign_Summary__c;
            pd.active = p.Active__c == true;
            pd.endDate = p.End_Date__c;
            pd.endDateLabel = p.End_Date__c != null ? formatDate(p.End_Date__c) : '';
            plist.add(pd);
        }
        out.promotions = plist;

        return out;
    }

    /**
     * Creates a new catalog tier (product level). Tier code is permanent and used in matrices and integrations.
     */
    @AuraEnabled
    public static Id createMembershipTier(String tierCode, String displayName, Decimal sortOrder, String description) {
        if (String.isBlank(tierCode) || String.isBlank(displayName)) {
            throw new AuraHandledException('Tier code and display name are required.');
        }
        String code = tierCode.trim();
        if (code.length() > 80) {
            throw new AuraHandledException('Tier code must be 80 characters or fewer.');
        }
        if (!Pattern.matches('^[A-Za-z][A-Za-z0-9_]*$', code)) {
            throw new AuraHandledException(
                'Tier code must start with a letter and contain only letters, numbers, and underscores (no spaces).'
            );
        }

        Membership_Tier_Definition__c row = new Membership_Tier_Definition__c(
            Name = displayName.trim(),
            Tier_Code__c = code,
            Sort_Order__c = sortOrder,
            Active__c = true,
            Description__c = description
        );
        try {
            insert row;
        } catch (DmlException e) {
            String em = e.getDmlMessage(0);
            if (em != null && em.containsIgnoreCase('duplicate')) {
                throw new AuraHandledException('A tier with this code already exists. Choose a different tier code.');
            }
            throw new AuraHandledException(em != null ? em : e.getMessage());
        }
        return row.Id;
    }

    private static String friendlyScope(String api) {
        if (api == null) {
            return '';
        }
        Map<String, String> m = new Map<String, String>{
            'Home_Club_Only' => 'Home club',
            'Regional_Network' => 'Regional',
            'Full_Network' => 'Full network'
        };
        return m.containsKey(api) ? m.get(api) : api.replace('_', ' ');
    }

    private static String formatDate(Date d) {
        Datetime dt = Datetime.newInstance(d.year(), d.month(), d.day());
        return dt.format('MMM d, yyyy');
    }
}
