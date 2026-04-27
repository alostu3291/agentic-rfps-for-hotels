public without sharing class MembershipDemoService {

    /** Stable demo identities — seed always attaches memberships + portraits to these emails (never “latest 3 contacts”). */
    private static final List<String> DEMO_CONTACT_EMAILS_ORDERED = new List<String>{
        'hub.demo.premier@example.com',
        'hub.demo.select@example.com',
        'hub.demo.corporate@example.com'
    };

    private static final List<String> DEMO_CONTACT_FIRST = new List<String>{ 'Alex', 'Jon', 'Sam' };
    private static final List<String> DEMO_CONTACT_LAST = new List<String>{ 'Rivera', 'Amos', 'Okonkwo' };
    private static final List<String> DEMO_CONTACT_CITIES = new List<String>{ 'New York', 'Toronto', 'Miami' };

    /** Packaged JPEG portraits (originally sourced from randomuser.me; shipped as Static Resources so LEX img loads without CSP setup). */
    private static final List<String> DEMO_PORTRAIT_RESOURCES = new List<String>{
        'MembershipHub_PortraitPremier',
        'MembershipHub_PortraitSelect',
        'MembershipHub_PortraitCorporate'
    };

    /** Used only if Static Resources are missing from the org (partial deploy). */
    private static final List<String> DEMO_PHOTO_URL_FALLBACK = new List<String>{
        'https://randomuser.me/api/portraits/men/32.jpg',
        'https://randomuser.me/api/portraits/women/44.jpg',
        'https://randomuser.me/api/portraits/men/85.jpg'
    };

    /** Strip query string — PageReference.getUrl() can append Aura/context params and exceed Url field (255). */
    private static String stripUrlQuery(String u) {
        if (String.isBlank(u)) {
            return u;
        }
        u = u.trim();
        Integer qi = u.indexOf('?');
        return qi > 0 ? u.substring(0, qi) : u;
    }

    private static String portraitUrlForSlot(Integer slot) {
        Integer idx = Math.mod(slot, DEMO_PORTRAIT_RESOURCES.size());
        PageReference pr = PageReference.forResource(DEMO_PORTRAIT_RESOURCES[idx]);
        if (pr != null) {
            String path = stripUrlQuery(pr.getUrl());
            if (String.isNotBlank(path) && path.length() <= 255) {
                return path;
            }
        }
        return DEMO_PHOTO_URL_FALLBACK[idx];
    }

    /**
     * Ensures the three canonical demo contacts exist, then sets Demo_Photo_URL__c (packaged portraits).
     * @return Contact Ids in Premier → Select → Corporate seed order.
     */
    private static List<Id> resolveSeedContacts() {
        Map<String, Contact> byLowerEmail = new Map<String, Contact>();
        for (Contact c : [SELECT Id, Email FROM Contact WHERE Email IN :DEMO_CONTACT_EMAILS_ORDERED]) {
            byLowerEmail.put(c.Email.toLowerCase(), c);
        }

        List<Contact> toInsert = new List<Contact>();
        for (Integer i = 0; i < DEMO_CONTACT_EMAILS_ORDERED.size(); i++) {
            String em = DEMO_CONTACT_EMAILS_ORDERED[i];
            if (!byLowerEmail.containsKey(em.toLowerCase())) {
                toInsert.add(
                    new Contact(
                        FirstName = DEMO_CONTACT_FIRST[i],
                        LastName = DEMO_CONTACT_LAST[i],
                        Email = em,
                        Phone = '(905) 555-' + String.valueOf(1210 + i),
                        MailingCity = DEMO_CONTACT_CITIES[i]
                    )
                );
            }
        }
        if (!toInsert.isEmpty()) {
            // Org duplicate rules can flag demo contacts (fuzzy name/email). Allow save so seed completes without manual merge UI.
            Database.DMLOptions dml = new Database.DMLOptions();
            dml.duplicateRuleHeader.allowSave = true;
            dml.duplicateRuleHeader.runAsCurrentUser = true;
            List<Database.SaveResult> insertResults = Database.insert(toInsert, dml);
            for (Integer ri = 0; ri < insertResults.size(); ri++) {
                if (!insertResults[ri].isSuccess()) {
                    String msg = insertResults[ri].getErrors().isEmpty()
                        ? 'Unknown error'
                        : insertResults[ri].getErrors()[0].getMessage();
                    throw new AuraHandledException('Demo contact insert blocked: ' + msg);
                }
            }
            for (Contact c : [SELECT Id, Email FROM Contact WHERE Email IN :DEMO_CONTACT_EMAILS_ORDERED]) {
                byLowerEmail.put(c.Email.toLowerCase(), c);
            }
        }

        List<Contact> photoUpdates = new List<Contact>();
        List<Id> orderedIds = new List<Id>();
        for (Integer i = 0; i < DEMO_CONTACT_EMAILS_ORDERED.size(); i++) {
            String em = DEMO_CONTACT_EMAILS_ORDERED[i];
            Contact existing = byLowerEmail.get(em.toLowerCase());
            if (existing == null) {
                throw new AuraHandledException('Demo seed could not resolve contact for ' + em);
            }
            orderedIds.add(existing.Id);
            photoUpdates.add(new Contact(Id = existing.Id, Demo_Photo_URL__c = portraitUrlForSlot(i)));
        }
        Database.DMLOptions updateDml = new Database.DMLOptions();
        updateDml.duplicateRuleHeader.allowSave = true;
        updateDml.duplicateRuleHeader.runAsCurrentUser = true;
        List<Database.SaveResult> updResults = Database.update(photoUpdates, updateDml);
        for (Integer ui = 0; ui < updResults.size(); ui++) {
            if (!updResults[ui].isSuccess()) {
                String msg = updResults[ui].getErrors().isEmpty()
                    ? 'Unknown error'
                    : updResults[ui].getErrors()[0].getMessage();
                throw new AuraHandledException('Demo contact photo update blocked: ' + msg);
            }
        }
        return orderedIds;
    }

    /** City-based venues for Locations tab & Command Center filter demos. First three tie to seeded memberships. */
    private static List<Location__c> buildDemoLocations() {
        List<String> venueNames = new List<String>{
            // United States
            'New York - Midtown Athletic',
            'Los Angeles - Westside Studio',
            'Miami - Brickell Athletic',
            'Chicago - Loop Fitness',
            'Houston - Memorial Club',
            'San Francisco - SoMa Wellness',
            'Phoenix - Scottsdale Trail',
            'Philadelphia - Center City Club',
            'Dallas - Uptown Athletic',
            'San Diego - Gaslamp Studio',
            'Austin - South Lamar Fitness',
            'Seattle - Capitol Hill Studio',
            'Boston - Back Bay Athletic',
            'Denver - RiNo Wellness',
            'Atlanta - Buckhead Club',
            'Washington - Georgetown Row',
            // Europe
            'London - Shoreditch Club',
            'Paris - Marais Studio',
            'Berlin - Mitte Athletic',
            'Madrid - Salamanca Wellness',
            'Rome - Prati Fitness',
            'Amsterdam - Jordaan Studio',
            'Dublin - Docklands Club',
            'Stockholm - Ostermalm Athletic',
            'Munich - Schwabing Club',
            'Barcelona - Eixample Studio',
            'Vienna - Innere Stadt Wellness',
            'Brussels - Ixelles Club'
        };
        List<Location__c> rows = new List<Location__c>();
        for (Integer i = 0; i < venueNames.size(); i++) {
            rows.add(new Location__c(Name = venueNames[i], Active__c = true, Sort_Order__c = (i + 1) * 10));
        }
        return rows;
    }

    private static Decimal standardMonthlyRate(Integer clubIndex, String tier) {
        Integer i = clubIndex != null ? clubIndex : 0;
        if (tier == 'Access') {
            return Decimal.valueOf(72 + i * 4);
        }
        if (tier == 'Select') {
            return Decimal.valueOf(114 + i * 5);
        }
        if (tier == 'Premier') {
            return Decimal.valueOf(178 + i * 7);
        }
        if (tier == 'Corporate') {
            return Decimal.valueOf(146 + i * 6);
        }
        return Decimal.valueOf(99);
    }

    private static String accessScopeForTier(String tier, Integer clubIndex) {
        Integer i = clubIndex != null ? clubIndex : 0;
        if (tier == 'Access') {
            return 'Home_Club_Only';
        }
        if (tier == 'Select') {
            return 'Regional_Network';
        }
        if (tier == 'Corporate') {
            return 'Full_Network';
        }
        return i < 5 ? 'Regional_Network' : 'Full_Network';
    }

    private static Map<String, Id> insertBenefitDefinitions() {
        List<Benefit_Definition__c> rows = new List<Benefit_Definition__c>{
            new Benefit_Definition__c(
                Name = 'Home club access',
                Category__c = 'Club_Access',
                Summary__c = 'Full floor access at the enrolled club during operating hours.',
                Sort_Order__c = 10
            ),
            new Benefit_Definition__c(
                Name = 'Regional network privileges',
                Category__c = 'Club_Access',
                Summary__c = 'Visit partner clubs across the metro / regional footprint.',
                Sort_Order__c = 20
            ),
            new Benefit_Definition__c(
                Name = 'Full network passport',
                Category__c = 'Club_Access',
                Summary__c = 'Nationwide reciprocal access outside the member’s primary market.',
                Sort_Order__c = 30
            ),
            new Benefit_Definition__c(
                Name = 'Guest passes (2 per month)',
                Category__c = 'Partner_Perks',
                Summary__c = 'Complimentary guest check-ins with advance booking.',
                Sort_Order__c = 40
            ),
            new Benefit_Definition__c(
                Name = 'Unlimited studio classes',
                Category__c = 'Wellness',
                Summary__c = 'HIIT, spin, yoga, and recovery sessions included.',
                Sort_Order__c = 50
            ),
            new Benefit_Definition__c(
                Name = 'Spa & recovery discount',
                Category__c = 'Wellness',
                Summary__c = 'Member pricing on massage, contrast therapy, and PT partners.',
                Sort_Order__c = 60
            ),
            new Benefit_Definition__c(
                Name = 'Digital coaching hub',
                Category__c = 'Digital',
                Summary__c = 'Programs, habit tracking, and wearable sync in the member app.',
                Sort_Order__c = 70
            ),
            new Benefit_Definition__c(
                Name = 'Employer utilization reporting',
                Category__c = 'Partner_Perks',
                Summary__c = 'Quarterly anonymized enrollment + participation exports for HR sponsors.',
                Sort_Order__c = 80
            )
        };
        insert rows;
        Map<String, Id> byName = new Map<String, Id>();
        for (Benefit_Definition__c b : rows) {
            byName.put(b.Name, b.Id);
        }
        return byName;
    }

    /** Canonical hub tiers — upserted so demo seed and tests stay aligned with Membership Tier Definitions. */
    private static Map<String, Id> upsertCanonicalTierDefinitions() {
        List<Membership_Tier_Definition__c> defs = new List<Membership_Tier_Definition__c>{
            new Membership_Tier_Definition__c(Name = 'Access', Tier_Code__c = 'Access', Sort_Order__c = 10, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Select', Tier_Code__c = 'Select', Sort_Order__c = 20, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Premier', Tier_Code__c = 'Premier', Sort_Order__c = 30, Active__c = true),
            new Membership_Tier_Definition__c(Name = 'Corporate', Tier_Code__c = 'Corporate', Sort_Order__c = 40, Active__c = true)
        };
        upsert defs Tier_Code__c;
        Map<String, Id> byCode = new Map<String, Id>();
        for (Membership_Tier_Definition__c d : defs) {
            byCode.put(d.Tier_Code__c, d.Id);
        }
        return byCode;
    }

    private static List<Membership_Tier_Benefit__c> tierBenefitRows(
        Id tierDefinitionId,
        Map<String, Id> benefitByName,
        List<String> benefitNames
    ) {
        List<Membership_Tier_Benefit__c> rows = new List<Membership_Tier_Benefit__c>();
        for (String bn : benefitNames) {
            Id bid = benefitByName.get(bn);
            if (bid != null && tierDefinitionId != null) {
                rows.add(new Membership_Tier_Benefit__c(Benefit_Definition__c = bid, Tier_Definition__c = tierDefinitionId));
            }
        }
        return rows;
    }

    private static void insertTierBenefitLinks(Map<String, Id> benefitByName, Map<String, Id> tierIdsByCode) {
        List<Membership_Tier_Benefit__c> links = new List<Membership_Tier_Benefit__c>();
        links.addAll(tierBenefitRows(tierIdsByCode.get('Access'), benefitByName, new List<String>{ 'Home club access', 'Digital coaching hub' }));
        links.addAll(tierBenefitRows(tierIdsByCode.get('Select'), benefitByName, new List<String>{
            'Home club access',
            'Guest passes (2 per month)',
            'Unlimited studio classes',
            'Digital coaching hub'
        }));
        links.addAll(tierBenefitRows(tierIdsByCode.get('Premier'), benefitByName, new List<String>{
            'Home club access',
            'Regional network privileges',
            'Guest passes (2 per month)',
            'Unlimited studio classes',
            'Spa & recovery discount',
            'Digital coaching hub'
        }));
        links.addAll(tierBenefitRows(tierIdsByCode.get('Corporate'), benefitByName, new List<String>{
            'Home club access',
            'Regional network privileges',
            'Full network passport',
            'Guest passes (2 per month)',
            'Unlimited studio classes',
            'Digital coaching hub',
            'Employer utilization reporting'
        }));
        insert links;
    }

    private static void insertLocationPricing(List<Location__c> locs, Map<String, Id> tierIdsByCode) {
        Integer maxClubs = Math.min(8, locs.size());
        List<String> tiers = new List<String>{ 'Access', 'Select', 'Premier', 'Corporate' };
        List<Location_Access_Price__c> laps = new List<Location_Access_Price__c>();
        for (Integer i = 0; i < maxClubs; i++) {
            Id locId = locs[i].Id;
            for (String tier : tiers) {
                Id tid = tierIdsByCode.get(tier);
                if (tid == null) {
                    continue;
                }
                laps.add(new Location_Access_Price__c(
                    Location__c = locId,
                    Tier_Definition__c = tid,
                    Monthly_Rate__c = standardMonthlyRate(i, tier),
                    Access_Scope__c = accessScopeForTier(tier, i)
                ));
            }
        }
        insert laps;
    }

    private static void insertPromotionCampaigns() {
        Date decEnd = Date.newInstance(2026, 12, 31);
        Date junEnd = Date.newInstance(2026, 6, 30);
        List<Promotion_Campaign__c> rows = new List<Promotion_Campaign__c>{
            new Promotion_Campaign__c(
                Name = 'Winter enrollment boost',
                Promo_Code__c = 'WINTER-BOOST-2026',
                Discount_Percent__c = 0.15,
                Primary_Agent_Role__c = 'Growth',
                Campaign_Summary__c = 'Outdoor traffic dip — Growth agent sequences paid trial → membership with urgency messaging.',
                Active__c = true,
                End_Date__c = decEnd
            ),
            new Promotion_Campaign__c(
                Name = 'Win-back reinstatement',
                Promo_Code__c = 'REACTIVATE-30',
                Discount_Percent__c = 0.30,
                Primary_Agent_Role__c = 'Retention',
                Campaign_Summary__c = '30% off first 3 billing cycles when returning within 120 days of cancel.',
                Active__c = true,
                End_Date__c = decEnd
            ),
            new Promotion_Campaign__c(
                Name = 'Corporate wellness sponsor',
                Promo_Code__c = 'CORP-WELLNESS-2026',
                Discount_Percent__c = 0.10,
                Primary_Agent_Role__c = 'Growth',
                Campaign_Summary__c = 'Employer-sponsored enrollment with simplified payroll deduction setup.',
                Active__c = true,
                End_Date__c = decEnd
            ),
            new Promotion_Campaign__c(
                Name = 'Family add-on bundle',
                Promo_Code__c = 'FAMILY-ADD',
                Discount_Percent__c = 0.05,
                Primary_Agent_Role__c = 'Intake',
                Campaign_Summary__c = 'Waived enrollment fee when adding a family member during intake.',
                Active__c = true,
                End_Date__c = junEnd
            ),
            new Promotion_Campaign__c(
                Name = 'Founders rate lock',
                Promo_Code__c = 'FOUNDERS-LOCK',
                Discount_Percent__c = 0.12,
                Primary_Agent_Role__c = 'Policy_Billing',
                Campaign_Summary__c = 'Locks promotional monthly rate through renewal window; Policy agent validates eligibility.',
                Active__c = true,
                End_Date__c = junEnd
            )
        };
        insert rows;
    }

    private static void insertDemoInvoices(List<Membership__c> mems, Decimal rPremier, Decimal rSelect, Decimal rCorpList) {
        if (mems == null || mems.isEmpty()) {
            return;
        }
        List<Membership_Invoice__c> inv = new List<Membership_Invoice__c>();

        Id m0 = mems[0].Id;
        inv.add(new Membership_Invoice__c(
            Membership__c = m0,
            Invoice_Date__c = Date.today().addMonths(-3),
            Total_Amount__c = rPremier,
            Status__c = 'Paid',
            Billing_Period_Label__c = buildPeriodLabel(Date.today().addMonths(-3)),
            Summary_Line__c = 'Monthly dues · autopay settled'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m0,
            Invoice_Date__c = Date.today().addMonths(-2),
            Total_Amount__c = (rPremier + 12.5),
            Status__c = 'Paid',
            Billing_Period_Label__c = buildPeriodLabel(Date.today().addMonths(-2)),
            Summary_Line__c = 'Dues + guest pass add-on'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m0,
            Invoice_Date__c = Date.today().addMonths(-1),
            Total_Amount__c = rPremier,
            Status__c = 'Paid',
            Billing_Period_Label__c = buildPeriodLabel(Date.today().addMonths(-1)),
            Summary_Line__c = 'Monthly dues'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m0,
            Invoice_Date__c = Date.today(),
            Total_Amount__c = (rPremier + 8),
            Status__c = 'Open',
            Billing_Period_Label__c = buildPeriodLabel(Date.today()),
            Summary_Line__c = 'Current cycle · statement open'
        ));

        Id m1 = mems[1].Id;
        inv.add(new Membership_Invoice__c(
            Membership__c = m1,
            Invoice_Date__c = Date.today().addMonths(-2),
            Total_Amount__c = rSelect,
            Status__c = 'Paid',
            Billing_Period_Label__c = buildPeriodLabel(Date.today().addMonths(-2)),
            Summary_Line__c = 'Membership recurring'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m1,
            Invoice_Date__c = Date.today().addMonths(-1),
            Total_Amount__c = (rSelect + 6),
            Status__c = 'Past_Due',
            Billing_Period_Label__c = buildPeriodLabel(Date.today().addMonths(-1)),
            Summary_Line__c = 'Past due · collections signal simulated'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m1,
            Invoice_Date__c = Date.today(),
            Total_Amount__c = rSelect,
            Status__c = 'Open',
            Billing_Period_Label__c = buildPeriodLabel(Date.today()),
            Summary_Line__c = 'Current invoice · retry scheduled'
        ));

        Id m2 = mems[2].Id;
        Decimal corpPromo = (rCorpList * Decimal.valueOf('0.90')).setScale(2);
        inv.add(new Membership_Invoice__c(
            Membership__c = m2,
            Invoice_Date__c = Date.today().addDays(-10),
            Total_Amount__c = (corpPromo * Decimal.valueOf('0.50')).setScale(2),
            Status__c = 'Paid',
            Billing_Period_Label__c = 'Enrollment window',
            Summary_Line__c = 'Prorated trial period'
        ));
        inv.add(new Membership_Invoice__c(
            Membership__c = m2,
            Invoice_Date__c = Date.today(),
            Total_Amount__c = corpPromo,
            Status__c = 'Open',
            Billing_Period_Label__c = buildPeriodLabel(Date.today()),
            Summary_Line__c = 'Corporate sponsor rate · CORP-WELLNESS-2026'
        ));

        insert inv;
    }

    private static String buildPeriodLabel(Date d) {
        if (d == null) {
            return '';
        }
        Datetime dt = Datetime.newInstance(d.year(), d.month(), d.day());
        return dt.format('MMMM yyyy');
    }

    @AuraEnabled
    public static Map<String, Object> seedDemoWorkspace() {
        List<Id> demoContactIds;
        try {
            demoContactIds = resolveSeedContacts();
        } catch (DmlException e) {
            throw new AuraHandledException(
                'Cannot create or update demo contacts — ensure Contact create/edit permission. (' + e.getMessage() + ')'
            );
        }

        Map<String, Id> tierIdsByCode = upsertCanonicalTierDefinitions();

        List<Location__c> locs = buildDemoLocations();
        insert locs;

        Map<String, Id> benefitIds = insertBenefitDefinitions();
        insertTierBenefitLinks(benefitIds, tierIdsByCode);
        insertLocationPricing(locs, tierIdsByCode);
        insertPromotionCampaigns();

        Decimal ratePremierNY = standardMonthlyRate(0, 'Premier');
        Decimal rateSelectLA = standardMonthlyRate(1, 'Select');
        Decimal rateCorpMiami = standardMonthlyRate(2, 'Corporate');

        List<Membership__c> mems = new List<Membership__c>();
        mems.add(new Membership__c(
            Contact__c = demoContactIds[0],
            Location__c = locs[0].Id,
            Tier_Definition__c = tierIdsByCode.get('Premier'),
            Status__c = 'Active',
            Start_Date__c = Date.today().addDays(-120),
            Monthly_Visit_Goal__c = 10,
            Visits_Last_30_Days__c = 12,
            Engagement_Score__c = 92,
            Risk_Level__c = 'Low',
            Last_Participation_Date__c = Date.today().addDays(-1),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            Current_Monthly_Rate__c = ratePremierNY,
            Contract_Language__c = 'English_United_States',
            Billing_Agreement__c = 'Monthly_Autopay_Card'
        ));
        mems.add(new Membership__c(
            Contact__c = demoContactIds[1],
            Location__c = locs[1].Id,
            Tier_Definition__c = tierIdsByCode.get('Select'),
            Status__c = 'At_Risk',
            Start_Date__c = Date.today().addDays(-200),
            Monthly_Visit_Goal__c = 8,
            Visits_Last_30_Days__c = 2,
            Engagement_Score__c = 38,
            Risk_Level__c = 'High',
            Last_Participation_Date__c = Date.today().addDays(-18),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 1,
            Current_Monthly_Rate__c = rateSelectLA,
            Collections_Exposure_Amount__c = (rateSelectLA * Decimal.valueOf('2.25')).setScale(2),
            Contract_Language__c = 'Spanish_United_States',
            Billing_Agreement__c = 'Monthly_Invoice_Email'
        ));
        mems.add(new Membership__c(
            Contact__c = demoContactIds[2],
            Location__c = locs[2].Id,
            Tier_Definition__c = tierIdsByCode.get('Corporate'),
            Status__c = 'Trial',
            Start_Date__c = Date.today().addDays(-14),
            Monthly_Visit_Goal__c = 6,
            Visits_Last_30_Days__c = 4,
            Engagement_Score__c = 62,
            Risk_Level__c = 'Medium',
            Employer_Account__c = null,
            Promo_Code_Used__c = 'CORP-WELLNESS-2026',
            Last_Participation_Date__c = Date.today().addDays(-3),
            Max_Freezes_Per_Year__c = 2,
            Freezes_Used_Rolling_Year__c = 0,
            Current_Monthly_Rate__c = (rateCorpMiami * Decimal.valueOf('0.90')).setScale(2),
            Contract_Language__c = 'English_United_States',
            Billing_Agreement__c = 'Corporate_Payroll_Deduction'
        ));
        insert mems;

        insertDemoInvoices(mems, ratePremierNY, rateSelectLA, rateCorpMiami);

        List<Participation_Event__c> evs = new List<Participation_Event__c>();
        for (Integer i = 0; i < 8; i++) {
            evs.add(new Participation_Event__c(
                Membership__c = mems[0].Id,
                Event_DateTime__c = System.now().addDays(-i * 3),
                Participation_Source__c = i < 4 ? 'Mobile_App_Check_In' : 'Access_Control_Scan',
                Source_Detail__c = Math.mod(i, 2) == 0 ? 'Main Club Floor' : 'Studio B — HIIT'
            ));
        }
        for (Integer i = 0; i < 3; i++) {
            evs.add(new Participation_Event__c(
                Membership__c = mems[1].Id,
                Event_DateTime__c = System.now().addDays(-10 - i * 5),
                Participation_Source__c = 'Staff_Manual_Entry',
                Source_Detail__c = 'Catch-up session logged by front desk'
            ));
        }
        for (Integer i = 0; i < 4; i++) {
            evs.add(new Participation_Event__c(
                Membership__c = mems[2].Id,
                Event_DateTime__c = System.now().addDays(-i * 4),
                Participation_Source__c = 'Website_Class_Booking',
                Source_Detail__c = 'Spin — instructor Riley'
            ));
        }
        insert evs;

        MembershipAutomationService.refreshParticipationRollups(mems[0].Id);
        MembershipAutomationService.refreshParticipationRollups(mems[1].Id);
        MembershipAutomationService.refreshParticipationRollups(mems[2].Id);

        // Rollups can promote/demote status & risk from visit math — re-assert the demo story so Command Center
        // collections workspace and At Risk KPIs stay populated after seed.
        update new List<Membership__c>{
            new Membership__c(
                Id = mems[1].Id,
                Status__c = 'At_Risk',
                Risk_Level__c = 'High',
                Collections_Exposure_Amount__c = (rateSelectLA * Decimal.valueOf('2.25')).setScale(2)
            ),
            new Membership__c(
                Id = mems[2].Id,
                Risk_Level__c = 'Medium',
                Status__c = 'Trial'
            )
        };

        MembershipAutomationService.logAgent(mems[0].Id, 'Intake', 'Signal Bonded', 'Member identity reconciled across app + access reader IDs.', 'Info', true);
        MembershipAutomationService.logAgent(mems[1].Id, 'Retention', 'Risk Escalation', '21-day dormancy detected. Personalized return offer drafted.', 'Warning', true);
        MembershipAutomationService.logAgent(mems[2].Id, 'Growth', 'Corporate Promo Applied', 'Enrollment matched to CORP-WELLNESS-2026. Employer reporting stub ready.', 'Success', true);

        Map<String, Object> out = new Map<String, Object>();
        out.put('membershipsCreated', mems.size());
        out.put('contactsUpdated', demoContactIds.size());
        out.put('locationsCreated', locs.size());
        return out;
    }

    /**
     * Deletes Membership Hub custom-object rows (catalog, participation, agent logs, memberships, locations).
     * Contacts are not deleted. Use before Seed demo for a clean reseed.
     */
    @AuraEnabled
    public static Map<String, Object> purgeDemoWorkspace() {
        List<Participation_Event__c> pe = [SELECT Id FROM Participation_Event__c];
        delete pe;

        List<Membership_Agent_Log__c> logs = [SELECT Id FROM Membership_Agent_Log__c];
        delete logs;

        List<Membership_Tier_Benefit__c> mtb = [SELECT Id FROM Membership_Tier_Benefit__c];
        delete mtb;

        List<Location_Access_Price__c> laps = [SELECT Id FROM Location_Access_Price__c];
        delete laps;

        List<Benefit_Definition__c> benefits = [SELECT Id FROM Benefit_Definition__c];
        delete benefits;

        List<Promotion_Campaign__c> promos = [SELECT Id FROM Promotion_Campaign__c];
        delete promos;

        List<Membership_Invoice__c> invs = [SELECT Id FROM Membership_Invoice__c];
        delete invs;

        List<Membership__c> mems = [SELECT Id FROM Membership__c];
        delete mems;

        List<Location__c> locs = [SELECT Id FROM Location__c];
        delete locs;

        Map<String, Object> out = new Map<String, Object>();
        out.put('participationEventsDeleted', pe.size());
        out.put('agentLogsDeleted', logs.size());
        out.put('tierBenefitLinksDeleted', mtb.size());
        out.put('locationPricingRowsDeleted', laps.size());
        out.put('benefitDefinitionsDeleted', benefits.size());
        out.put('promotionsDeleted', promos.size());
        out.put('membershipInvoicesDeleted', invs.size());
        out.put('membershipsDeleted', mems.size());
        out.put('locationsDeleted', locs.size());
        return out;
    }

    @AuraEnabled
    public static Map<String, Object> simulateAgentPulse() {
        List<Membership__c> mList = [SELECT Id FROM Membership__c ORDER BY LastModifiedDate DESC LIMIT 12];
        if (mList.isEmpty()) {
            throw new AuraHandledException('Create demo data first using Seed Demo.');
        }
        Integer idx = Math.mod(Math.abs(Crypto.getRandomInteger()), mList.size());
        Id mid = mList[idx].Id;

        List<String> msgs = new List<String>{
            'Cross-checked participation streak vs class bookings — no anomalies.',
            'Queued SMS digest for weekly summary preferences.',
            'Synced loyalty tier benefits with POS catalog (simulated).',
            'Evaluated freeze eligibility window for upcoming travel season.',
            'Reserved guest pass for referral pipeline (pending member opt-in).'
        };
        Integer midx = Math.mod(Math.abs(Crypto.getRandomInteger()), msgs.size());

        MembershipAutomationService.logAgent(mid, 'System', 'Background Sweep', msgs[midx], 'Info', true);
        Map<String, Object> out = new Map<String, Object>();
        out.put('membershipId', mid);
        return out;
    }
}
