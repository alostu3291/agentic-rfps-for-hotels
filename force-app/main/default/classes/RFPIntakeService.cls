public with sharing class RFPIntakeService {

    private static final List<String> AVAILABLE_MARKETS = new List<String>{
        'Boston Metro', 'Miami-Fort Lauderdale', 'Seattle Metro',
        'Denver Metro', 'Atlanta Metro', 'Washington DC Metro'
    };

    @AuraEnabled
    public static Map<String, Object> syncNewRfp(String source) {
      try {
        Set<String> usedMarkets = new Set<String>();
        for (RFP__c rfp : [SELECT Market__c FROM RFP__c WHERE Market__c != null]) {
            usedMarkets.add(rfp.Market__c);
        }

        List<String> available = new List<String>();
        for (String m : AVAILABLE_MARKETS) {
            if (!usedMarkets.contains(m)) available.add(m);
        }
        if (available.isEmpty()) {
            throw new AuraHandledException('All available markets have active RFPs. No new markets to sync.');
        }

        Integer idx = Math.mod(Math.abs(Crypto.getRandomInteger()), available.size());
        String market = available[idx];

        List<Account> accounts = [SELECT Id, Name FROM Account WHERE Name IN (
            'Meridian Global Corp', 'Vanguard Financial Enterprises',
            'Pinnacle Healthcare Corp', 'Catalyst Energy Global', 'Apex Consulting Industries'
        ) LIMIT 5];
        if (accounts.isEmpty()) {
            throw new AuraHandledException('No demo accounts found. Run mock data seed first.');
        }
        Account acct = accounts[Math.mod(Math.abs(Crypto.getRandomInteger()), accounts.size())];

        String prefix = 'RFP';
        if (source == 'Cvent Transient') prefix = 'CVT';
        else if (source == 'HRS') prefix = 'HRS';
        else if (source == 'Sabre Hotel RFP') prefix = 'SBR';
        else if (source == 'Nexus IT') prefix = 'NXT';

        RFP__c rfp = new RFP__c();
        rfp.Account__c = acct.Id;
        rfp.CVENT_RFP_ID__c = prefix + '-' + String.valueOf(Math.abs(Crypto.getRandomInteger())).left(6);
        rfp.Market__c = market;
        rfp.Status__c = 'New';
        rfp.Priority__c = new List<String>{'High', 'Medium', 'High', 'Medium'}[Math.mod(Math.abs(Crypto.getRandomInteger()), 4)];
        rfp.RFP_Received_Date__c = Date.today();
        rfp.Contract_Start_Date__c = Date.today().addDays(30);
        rfp.Contract_End_Date__c = Date.today().addDays(395);
        rfp.Client_Requirements__c = 'Standard corporate rate program. Includes dynamic rate parity, LRA where available, and quarterly business reviews.';
        rfp.Travel_Policy_Notes__c = 'Travelers should book preferred properties. Pre-approval required for rates exceeding policy threshold.';
        insert rfp;

        List<Hotel_RFP_Line_Item__c> items = buildMarketItems(rfp.Id, market, source);
        insert items;

        Decimal totalNights = 0;
        Decimal totalRevenue = 0;
        for (Hotel_RFP_Line_Item__c item : items) {
            totalNights += item.Estimated_Room_Nights__c != null ? item.Estimated_Room_Nights__c : 0;
            Decimal rate = item.Proposed_Rate__c != null ? item.Proposed_Rate__c : 0;
            totalRevenue += rate * (item.Estimated_Room_Nights__c != null ? item.Estimated_Room_Nights__c : 0);
        }
        rfp.Total_Room_Nights__c = totalNights;
        rfp.Estimated_Revenue__c = totalRevenue;
        update rfp;

        rfp = [SELECT Id, Name, Market__c, Account__r.Name FROM RFP__c WHERE Id = :rfp.Id];

        Map<String, Object> result = new Map<String, Object>();
        result.put('rfpId', rfp.Id);
        result.put('rfpName', rfp.Name);
        result.put('market', rfp.Market__c);
        result.put('clientName', rfp.Account__r.Name);
        result.put('hotelCount', items.size());
        return result;
      } catch (AuraHandledException e) {
        throw e;
      } catch (Exception e) {
        throw new AuraHandledException(e.getMessage());
      }
    }

    // ── Market Info ──

    private class MktInfo {
        String name, size, industries, rateDir, revparTrend;
        Decimal avgRate, ratePct, revpar, occ;
    }

    private static MktInfo mi(String name, String size, String industries, Decimal avg, String dir, Decimal pct, Decimal rev, String revT, Decimal occ) {
        MktInfo m = new MktInfo();
        m.name = name; m.size = size; m.industries = industries; m.avgRate = avg;
        m.rateDir = dir; m.ratePct = pct; m.revpar = rev; m.revparTrend = revT; m.occ = occ;
        return m;
    }

    private static MktInfo getMktInfo(String market) {
        if (market == 'Boston Metro') return mi('Boston Metro', '$2.1B', 'healthcare, biotech, higher education, and financial services', 245, 'up', 3.2, 178, 'up 4.1% YoY', 76.8);
        if (market == 'Miami-Fort Lauderdale') return mi('Miami-Fort Lauderdale', '$1.8B', 'tourism, cruise operations, international trade, and financial services', 235, 'up', 4.5, 165, 'up 5.2% YoY', 74.2);
        if (market == 'Seattle Metro') return mi('Seattle Metro', '$1.9B', 'technology, aerospace, e-commerce, and healthcare', 255, 'up', 2.8, 185, 'up 3.5% YoY', 77.5);
        if (market == 'Denver Metro') return mi('Denver Metro', '$1.4B', 'energy, aerospace, telecommunications, and outdoor recreation', 215, 'stable at', 1.9, 152, 'up 2.3% YoY', 73.5);
        if (market == 'Atlanta Metro') return mi('Atlanta Metro', '$2.3B', 'logistics, media & entertainment, telecommunications, and healthcare', 225, 'up', 2.5, 158, 'up 3.1% YoY', 72.8);
        if (market == 'Washington DC Metro') return mi('Washington DC Metro', '$3.2B', 'federal government, defense contracting, consulting, and nonprofit organizations', 275, 'up', 3.8, 198, 'up 4.5% YoY', 75.2);
        return null;
    }

    // ── Build Line Items Per Market ──

    private static List<Hotel_RFP_Line_Item__c> buildMarketItems(Id rfpId, String market, String source) {
        MktInfo mi = getMktInfo(market);
        List<Hotel_RFP_Line_Item__c> items = new List<Hotel_RFP_Line_Item__c>();

        if (market == 'Boston Metro') {
            items.add(bld(rfpId, mi, source, 'Hilton Boston Back Bay', 'Hilton Hotels & Resorts', '40 Dalton St', 'Boston', 'MA', '02115', '(617) 236-1100', 4.0, 269, 249, 239, 1400, 'Deluxe King', 400, false, 'WiFi;Fitness Center;Business Center;Lounge Access', 10, 75, 'Direct Bill', 'Marathon Weekend (Apr), Graduation Week (May-Jun)', '24-hour cancellation required.', 'Full first night charged.', 'Premier Back Bay property adjacent to Prudential Center and Hynes Convention Center. Completed $28M renovation in 2024.', new List<String>{'Healthcare & biotech travelers (Longwood Medical, Cambridge corridor)', 'Financial services (State Street, Fidelity, downtown firms)', 'Technology sector demand (Route 128, Kendall Square)', 'Convention overflow from Hynes and BCEC'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Boston Downtown', 'DoubleTree by Hilton', '821 Washington St', 'Boston', 'MA', '02111', '(617) 956-7900', 3.5, 229, 209, 199, 1200, 'Standard King', 200, false, 'WiFi;Fitness Center;Restaurant', 8, 50, 'Credit Card at Checkout', 'Marathon Weekend (Apr), Dec 23-Jan 2', '48-hour cancellation.', 'Full first night charged.', 'Centrally located downtown hotel in the Theater District. Walking distance to Boston Common, Chinatown, and Financial District.', new List<String>{'Theater District entertainment demand', 'Downtown financial and legal sector', 'Medical tourism (Tufts Medical Center adjacent)', 'Convention attendee overflow'}));
            items.add(bld(rfpId, mi, source, 'Hampton Inn Boston Seaport', 'Hampton by Hilton', '320 D St', 'Boston', 'MA', '02127', '(617) onal-1500', 3.0, 199, 179, 169, 1600, 'Standard King', 100, true, 'Complimentary Breakfast;WiFi;Fitness Center', 0, 0, 'Corporate Card', 'Dec 23-Jan 2', 'Same-day cancellation by 6 PM.', 'One night charged.', 'Modern select-service property in the rapidly growing Seaport/Innovation District. Adjacent to Boston Convention Center.', new List<String>{'Innovation District tech companies', 'BCEC convention demand', 'Seaport waterfront development growth', 'Life sciences corridor spillover'}));
            items.add(bld(rfpId, mi, source, 'Homewood Suites Boston Cambridge', 'Homewood Suites', '60 Monsignor O\'Brien Hwy', 'Cambridge', 'MA', '02141', '(617) 234-1234', 3.0, 219, 195, 185, 1100, 'Studio Suite', 150, true, 'Complimentary Breakfast;WiFi;Parking;Fitness Center;Kitchen', 5, 0, 'Direct Bill', 'Graduation Week (May-Jun), Dec 23-Jan 2', '48-hour cancellation.', 'One night charged.', 'Extended-stay property near Kendall Square and MIT. Ideal for project-based corporate stays in the Cambridge biotech hub.', new List<String>{'Biotech extended stays (Kendall Square, Cambridge)', 'MIT and Harvard affiliated travelers', 'Consulting firm project teams', 'Healthcare research collaborations'}));
        }
        else if (market == 'Miami-Fort Lauderdale') {
            items.add(bld(rfpId, mi, source, 'Conrad Miami', 'Conrad Hotels & Resorts', '1395 Brickell Ave', 'Miami', 'FL', '33131', '(305) 523-6800', 4.5, 319, 295, 279, 1200, 'Deluxe King', 500, false, 'WiFi;Fitness Center;Pool;Spa;Lounge Access;Valet Parking', 10, 100, 'Direct Bill', 'Art Basel (Dec 1-4), Ultra Music Festival (Mar), Dec 20-Jan 3', '72-hour cancellation required.', 'Full first night + tax.', 'Luxury Brickell property with panoramic bay views. Central to Miami\'s financial district with direct Metromover access.', new List<String>{'Latin American banking and trade (Brickell financial hub)', 'International corporate headquarters', 'Legal and consulting firms (downtown corridor)', 'Luxury leisure crossover demand'}));
            items.add(bld(rfpId, mi, source, 'Hilton Fort Lauderdale Beach', 'Hilton Hotels & Resorts', '505 N Fort Lauderdale Beach Blvd', 'Fort Lauderdale', 'FL', '33304', '(954) 760-7177', 4.0, 279, 259, 249, 1000, 'Deluxe King Ocean View', 350, false, 'WiFi;Pool;Fitness Center;Restaurant;Beach Access', 10, 75, 'Direct Bill', 'Spring Break (Mar), Boat Show (Oct), Dec 20-Jan 3', '48-hour cancellation.', 'Full first night charged.', 'Beachfront resort property ideal for corporate retreats and incentive travel. Recently renovated meeting spaces.', new List<String>{'Corporate retreat and incentive travel', 'Cruise line pre/post hotel demand', 'Marine industry (Boat Show, yachting)', 'Healthcare conferences'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Miami Airport', 'DoubleTree by Hilton', '711 NW 72nd Ave', 'Miami', 'FL', '33126', '(305) 261-3800', 3.5, 199, 179, 169, 1400, 'Standard King', 200, true, 'WiFi;Parking;Fitness Center;Airport Shuttle;Pool', 8, 0, 'Credit Card at Checkout', 'Dec 20-Jan 3', '24-hour cancellation.', 'One night charged.', 'Convenient airport-adjacent property with complimentary shuttle. Popular for early/late flights and connection stays.', new List<String>{'Airport transit and connection demand', 'Doral business park corporate travelers', 'Latin American trade route travelers', 'Cost-conscious project teams'}));
            items.add(bld(rfpId, mi, source, 'Hampton Inn Miami Brickell', 'Hampton by Hilton', '50 SW 12th St', 'Miami', 'FL', '33130', '(305) 377-0700', 3.0, 179, 159, 149, 1500, 'Standard King', 100, true, 'Complimentary Breakfast;WiFi;Fitness Center;Pool', 0, 0, 'Corporate Card', 'Art Basel (Dec 1-4), Dec 20-Jan 3', 'Same-day by 6 PM.', 'One night charged.', 'Select-service property at the edge of Brickell, offering strong value positioning for the Miami financial district.', new List<String>{'Junior-level financial sector travelers', 'Government and municipal workers', 'Healthcare workers (Jackson Memorial nearby)', 'Tech startup teams'}));
        }
        else if (market == 'Seattle Metro') {
            items.add(bld(rfpId, mi, source, 'Hilton Seattle Downtown', 'Hilton Hotels & Resorts', '1301 6th Ave', 'Seattle', 'WA', '98101', '(206) 624-0500', 4.0, 279, 259, 249, 1300, 'Deluxe King', 400, false, 'WiFi;Fitness Center;Business Center;Restaurant', 10, 75, 'Direct Bill', 'PAX West (Sep), Seafair (Jul-Aug), Dec 20-Jan 3', '24-hour cancellation required.', 'Full first night charged.', 'Full-service downtown property near Pike Place Market and the convention center. Strong tech-sector corporate base.', new List<String>{'Technology headquarters demand (Amazon, Microsoft, Meta)', 'Aerospace sector (Boeing, Blue Origin)', 'Healthcare and biotech (Fred Hutch, UW Medicine)', 'Convention center events and trade shows'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Seattle Airport', 'DoubleTree by Hilton', '18740 International Blvd', 'SeaTac', 'WA', '98188', '(206) 246-8600', 3.5, 199, 179, 169, 1500, 'Standard King', 200, true, 'WiFi;Parking;Fitness Center;Airport Shuttle;Restaurant', 8, 0, 'Credit Card at Checkout', 'Dec 20-Jan 3', '48-hour cancellation.', 'Full first night charged.', 'Airport-adjacent property with Link Light Rail access to downtown. Strong value option for transient corporate travel.', new List<String>{'Airport transit demand', 'South King County industrial travelers', 'Alaska Airlines hub connectivity', 'Cost-conscious tech contractor teams'}));
            items.add(bld(rfpId, mi, source, 'Hilton Garden Inn Seattle Bellevue', 'Hilton Garden Inn', '15200 SE 37th St', 'Bellevue', 'WA', '98006', '(425) 562-4200', 3.5, 239, 219, 209, 1100, 'Standard King', 150, false, 'WiFi;Fitness Center;Business Center;Restaurant', 8, 50, 'Corporate Card', 'Dec 20-Jan 3', '24-hour cancellation.', 'One night charged.', 'Eastside property serving Bellevue\'s growing tech corridor. Near Microsoft campus and T-Mobile headquarters.', new List<String>{'Microsoft and T-Mobile campus travelers', 'Eastside tech corridor demand', 'Meta and Google Bellevue office expansion', 'Consulting teams on Eastside engagements'}));
            items.add(bld(rfpId, mi, source, 'Hampton Inn Seattle Northgate', 'Hampton by Hilton', '13300 Stone Ave N', 'Seattle', 'WA', '98133', '(206) 571-3700', 3.0, 169, 149, 139, 1600, 'Standard King', 75, true, 'Complimentary Breakfast;WiFi;Parking;Fitness Center', 0, 0, 'Corporate Card', 'None', 'Same-day by 6 PM.', 'One night charged.', 'Value-positioned Northgate property with light rail access. Budget-friendly option for extended project stays.', new List<String>{'North Seattle healthcare (Northwest Hospital)', 'University of Washington affiliated', 'Light rail connected to downtown', 'Extended-stay project teams'}));
        }
        else if (market == 'Denver Metro') {
            items.add(bld(rfpId, mi, source, 'Hilton Denver City Center', 'Hilton Hotels & Resorts', '1701 California St', 'Denver', 'CO', '80202', '(303) 297-1300', 4.0, 249, 229, 219, 1300, 'Deluxe King', 350, false, 'WiFi;Fitness Center;Business Center;Restaurant;Lounge Access', 10, 75, 'Direct Bill', 'National Western Stock Show (Jan), Great American Beer Fest (Oct), Dec 20-Jan 3', '24-hour cancellation required.', 'Full first night charged.', 'Premier downtown property on the 16th Street Mall. Walking distance to Colorado Convention Center and Union Station.', new List<String>{'Energy sector headquarters (DCP Midstream, Newmont)', 'Aerospace and defense (Lockheed Martin, Ball Corp)', 'Telecommunications (DISH Network, Lumen)', 'Convention center event demand'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Denver Tech Center', 'DoubleTree by Hilton', '7801 E Orchard Rd', 'Greenwood Village', 'CO', '80111', '(303) 779-6161', 3.5, 189, 169, 159, 1400, 'Standard King', 200, true, 'WiFi;Parking;Fitness Center;Pool;Restaurant', 8, 0, 'Credit Card at Checkout', 'Dec 20-Jan 3', '48-hour cancellation.', 'One night charged.', 'South Denver Tech Center location serving the concentration of corporate offices along the I-25 corridor.', new List<String>{'Denver Tech Center corporate offices', 'IT and telecommunications sector', 'Financial services (Charles Schwab, Arrow Electronics)', 'Healthcare administration'}));
            items.add(bld(rfpId, mi, source, 'Hilton Garden Inn Denver Union Station', 'Hilton Garden Inn', '1999 Chestnut Pl', 'Denver', 'CO', '80202', '(303) 292-9090', 3.5, 229, 209, 199, 1100, 'Standard King', 150, false, 'WiFi;Fitness Center;Business Center;Restaurant', 8, 50, 'Corporate Card', 'Stock Show (Jan), Dec 20-Jan 3', '24-hour cancellation.', 'One night charged.', 'Modern property in Denver\'s revitalized LoDo district adjacent to Union Station. A-Line rail to airport.', new List<String>{'Downtown corporate meetings and events', 'Transit-connected travelers (A-Line to DEN)', 'Energy industry professionals', 'Startup and venture capital ecosystem'}));
            items.add(bld(rfpId, mi, source, 'Home2 Suites Denver Airport', 'Home2 Suites', '22400 E Crestline Ave', 'Aurora', 'CO', '80015', '(303) 375-2200', 3.0, 149, 129, 119, 1500, 'Standard Studio', 50, true, 'Complimentary Breakfast;WiFi;Parking;Fitness Center;Kitchen', 0, 0, 'Corporate Card', 'None', 'Same-day by 6 PM.', 'One night charged.', 'Extended-stay airport-area property. Ideal for project teams and cost-conscious travelers needing DEN proximity.', new List<String>{'Airport-area demand', 'Buckley SFB military/defense travelers', 'Extended-stay project teams', 'Cost-conscious transient travelers'}));
        }
        else if (market == 'Atlanta Metro') {
            items.add(bld(rfpId, mi, source, 'Conrad Atlanta Buckhead', 'Conrad Hotels & Resorts', '10 Alliance Center', 'Atlanta', 'GA', '30326', '(404) 949-0000', 4.5, 299, 279, 269, 1100, 'Deluxe King', 500, false, 'WiFi;Fitness Center;Spa;Pool;Lounge Access;Valet Parking', 10, 100, 'Direct Bill', 'DragonCon (Sep), SEC Championship (Dec), Dec 20-Jan 3', '72-hour cancellation required.', 'Full first night + tax.', 'Luxury Buckhead property in Alliance Center. Premier address for C-suite and executive corporate travel to Atlanta.', new List<String>{'Fortune 500 headquarters (Coca-Cola, UPS, Delta, Home Depot)', 'Media and entertainment (CNN, Turner Broadcasting)', 'Consulting and professional services', 'Buckhead financial district executives'}));
            items.add(bld(rfpId, mi, source, 'Hilton Atlanta Downtown', 'Hilton Hotels & Resorts', '255 Courtland St NE', 'Atlanta', 'GA', '30303', '(404) 659-2000', 4.0, 239, 219, 209, 1300, 'Deluxe King', 350, false, 'WiFi;Fitness Center;Pool;Business Center;Restaurant', 10, 75, 'Direct Bill', 'DragonCon (Sep), Peach Bowl (Dec/Jan), Dec 20-Jan 3', '24-hour cancellation.', 'Full first night charged.', 'Flagship downtown property adjacent to Centennial Olympic Park and Georgia World Congress Center. MARTA rail accessible.', new List<String>{'Georgia World Congress Center conventions', 'Downtown government and civic travelers', 'Georgia State University and Grady Hospital', 'Entertainment and sports events (State Farm Arena, Mercedes-Benz)'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Atlanta Perimeter', 'DoubleTree by Hilton', '4386 Chamblee Dunwoody Rd', 'Atlanta', 'GA', '30341', '(770) 457-6363', 3.5, 179, 159, 149, 1400, 'Standard King', 200, true, 'WiFi;Parking;Fitness Center;Pool;Restaurant', 8, 0, 'Credit Card at Checkout', 'Dec 20-Jan 3', '48-hour cancellation.', 'One night charged.', 'Perimeter Center property serving the concentration of corporate offices along I-285. MARTA Dunwoody station nearby.', new List<String>{'Perimeter Center corporate offices (State Farm, Cox Enterprises)', 'Healthcare (Northside Hospital, Children\'s Healthcare)', 'Technology firms (NCR, Sage Software)', 'CDC and public health travelers'}));
            items.add(bld(rfpId, mi, source, 'Hampton Inn Atlanta Midtown', 'Hampton by Hilton', '244 North Ave NE', 'Atlanta', 'GA', '30308', '(404) 881-0881', 3.0, 169, 149, 139, 1500, 'Standard King', 100, true, 'Complimentary Breakfast;WiFi;Fitness Center', 0, 0, 'Corporate Card', 'DragonCon (Sep), Dec 20-Jan 3', 'Same-day by 6 PM.', 'One night charged.', 'Midtown location near Georgia Tech and the growing tech/startup corridor. MARTA North Avenue station adjacent.', new List<String>{'Georgia Tech research and recruiting', 'Midtown tech corridor growth', 'Healthcare (Emory Midtown, Piedmont)', 'Arts and cultural institution travelers'}));
        }
        else if (market == 'Washington DC Metro') {
            items.add(bld(rfpId, mi, source, 'Hilton Washington DC Capitol Hill', 'Hilton Hotels & Resorts', '525 New Jersey Ave NW', 'Washington', 'DC', '20001', '(202) 393-1000', 4.0, 299, 279, 269, 1200, 'Deluxe King', 400, false, 'WiFi;Fitness Center;Business Center;Restaurant;Lounge Access', 10, 75, 'Direct Bill', 'Cherry Blossom Festival (Mar-Apr), Fourth of July, Inauguration, Dec 20-Jan 3', '24-hour cancellation required.', 'Full first night charged.', 'Capitol Hill property steps from Union Station and the U.S. Capitol. Primary choice for government affairs and advocacy travel.', new List<String>{'Federal government affairs and lobbying', 'Defense contractor meetings (Pentagon, Crystal City)', 'Congressional and legislative travel', 'Nonprofit and association headquarters'}));
            items.add(bld(rfpId, mi, source, 'DoubleTree by Hilton Washington DC', 'DoubleTree by Hilton', '1515 Rhode Island Ave NW', 'Washington', 'DC', '20005', '(202) 232-7000', 3.5, 249, 229, 219, 1100, 'Standard King', 250, false, 'WiFi;Fitness Center;Restaurant', 8, 50, 'Direct Bill', 'Cherry Blossom (Mar-Apr), Dec 20-Jan 3', '48-hour cancellation.', 'Full first night charged.', 'Dupont Circle area property convenient to K Street corridor and Embassy Row. Metro accessible via Dupont Circle station.', new List<String>{'K Street consulting and lobbying firms', 'Embassy and international organization travelers', 'Think tanks and policy research', 'Professional association meetings'}));
            items.add(bld(rfpId, mi, source, 'Hilton Garden Inn Georgetown', 'Hilton Garden Inn', '2201 M St NW', 'Washington', 'DC', '20037', '(202) 974-6010', 3.5, 269, 249, 239, 1000, 'Standard King', 200, false, 'WiFi;Fitness Center;Business Center;Restaurant', 8, 50, 'Corporate Card', 'Cherry Blossom (Mar-Apr), Inauguration, Dec 20-Jan 3', '24-hour cancellation.', 'One night charged.', 'West End/Georgetown property near George Washington University. Walking distance to State Department and World Bank.', new List<String>{'State Department and diplomatic travelers', 'World Bank and IMF affiliates', 'Georgetown University affiliated', 'West End consulting firm teams'}));
            items.add(bld(rfpId, mi, source, 'Hampton Inn Alexandria Old Town', 'Hampton by Hilton', '1616 King St', 'Alexandria', 'VA', '22314', '(703) 299-9900', 3.0, 199, 179, 169, 1400, 'Standard King', 100, true, 'Complimentary Breakfast;WiFi;Fitness Center', 0, 0, 'Corporate Card', 'Dec 20-Jan 3', 'Same-day by 6 PM.', 'One night charged.', 'Historic Old Town Alexandria property near King Street Metro. Value option for Pentagon and Crystal City travelers.', new List<String>{'Pentagon and DoD civilian travelers', 'Patent and Trademark Office (nearby Alexandria)', 'Defense contractor teams (Crystal City, Rosslyn)', 'GSA and federal agency budget travelers'}));
        }

        return items;
    }

    // ── Line Item Builder ──

    private static Hotel_RFP_Line_Item__c bld(
        Id rfpId, MktInfo mi, String source,
        String hotelName, String brand, String addr, String city, String state, String zip, String phone,
        Decimal stars, Decimal curRate, Decimal propRate, Decimal lastRate,
        Integer nights, String roomType, Integer minN, Boolean lra,
        String amenities, Decimal comm, Decimal earlyDep, String pay,
        String blackout, String cancel, String noShow,
        String propDesc, List<String> drivers
    ) {
        String mktCode = mi.name.left(3).toUpperCase();
        String brandCode = brand.contains('Conrad') ? 'CNR' : brand.contains('Waldorf') ? 'WA' :
            brand.contains('DoubleTree') ? 'DBT' : brand.contains('Garden') ? 'HGI' :
            brand.contains('Hampton') ? 'HMP' : brand.contains('Homewood') ? 'HWS' :
            brand.contains('Home2') ? 'H2S' : brand.contains('Embassy') ? 'EMB' : 'HLT';

        Hotel_RFP_Line_Item__c item = new Hotel_RFP_Line_Item__c();
        item.Name = hotelName + ' | ' + mi.name;
        item.RFP__c = rfpId;
        item.Hotel_Name__c = hotelName;
        item.Hotel_Brand__c = brand;
        item.Hotel_Address__c = addr;
        item.Hotel_City__c = city;
        item.Hotel_State__c = state;
        item.Hotel_Country__c = 'US';
        item.Hotel_Postal_Code__c = zip;
        item.Hotel_Phone__c = phone;
        item.Hotel_Market__c = mi.name;
        item.Star_Rating__c = stars;
        item.CVENT_Property_Code__c = 'PROP-' + mktCode + '-' + String.valueOf(Math.abs(Crypto.getRandomInteger())).left(3);
        item.Internal_Hotel_Code__c = brandCode + '-' + String.valueOf(Math.abs(Crypto.getRandomInteger())).left(5);
        item.Current_Rate__c = curRate;
        item.Proposed_Rate__c = propRate;
        item.Last_Year_Rate__c = lastRate;
        item.Estimated_Room_Nights__c = nights;
        item.Negotiation_Status__c = 'Research Complete';
        item.Room_Type__c = roomType;
        item.Min_Night_Commitment__c = minN;
        item.Last_Room_Availability__c = lra;
        item.Amenities_Included__c = amenities;
        item.Commission_Percentage__c = comm;
        item.Early_Departure_Fee__c = earlyDep;
        item.Payment_Terms__c = pay;
        item.Blackout_Dates__c = blackout;
        item.Cancellation_Policy__c = cancel;
        item.No_Show_Policy__c = noShow;
        item.Rate_Valid_From__c = Date.today().addDays(30);
        item.Rate_Valid_To__c = Date.today().addDays(395);

        item.Deep_Research_Summary__c = genResearch(mi, hotelName, brand, stars, addr, city, propRate, curRate, nights, propDesc, drivers);
        item.Rate_Justification__c = genJustification(mi, hotelName, stars, propRate, curRate, lastRate, nights);
        item.Competitive_Analysis__c = genCompetitive(mi, hotelName, brand, stars, propRate, lra, comm);

        return item;
    }

    // ── Research Content Generation ──

    private static String genResearch(MktInfo mi, String name, String brand, Decimal stars, String addr, String city, Decimal propRate, Decimal curRate, Integer nights, String propDesc, List<String> drivers) {
        String tier = stars >= 4.5 ? 'luxury' : stars >= 4.0 ? 'upper upscale' : stars >= 3.5 ? 'upscale' : 'upper midscale';
        Decimal changePct = curRate > 0 ? (Math.abs(curRate - propRate) / curRate * 100).setScale(1) : 0;
        String changeDir = propRate < curRate ? 'reduction' : 'increase';
        Decimal annualSpend = propRate * nights;
        Decimal brandOcc = mi.occ + 2.4;

        String r = '## Market Overview \u2014 ' + mi.name + '\n\n' +
            'The ' + mi.name + ' corporate lodging market represents approximately ' + mi.size + ' in annual hotel spend, driven primarily by ' + mi.industries + '. ' +
            'Current market conditions show rates ' + mi.rateDir + ' ' + mi.ratePct + '% year-over-year, with average negotiated corporate rates at approximately $' + mi.avgRate.intValue() + '/night.\n\n' +
            '### RevPAR & Occupancy Trends\n' +
            '- Market RevPAR: $' + mi.revpar.intValue() + ' (' + mi.revparTrend + ')\n' +
            '- Average occupancy: ' + mi.occ + '% (trailing 12-month average)\n' +
            '- Year-over-year rate movement: ' + mi.rateDir + ' ' + mi.ratePct + '%\n' +
            '- ' + brand + ' portfolio: ' + brandOcc + '% occupancy, outperforming market by 2.4 pts\n\n' +
            '## Property Analysis \u2014 ' + name + '\n\n' +
            name + ' is a ' + stars + '-star ' + tier + ' property located at ' + addr + ', ' + city + '. ' + propDesc + '\n\n' +
            '### Demand Drivers\n';

        for (String d : drivers) {
            r += '- ' + d + '\n';
        }

        r += '\n### Rate Positioning\n' +
            'The proposed rate of $' + propRate.intValue() + '/night positions this property competitively within the ' + mi.name + ' ' + tier + ' segment. ' +
            'Compared to the current rate of $' + curRate.intValue() + '/night, this represents a ' + changeDir + ' of ' + changePct + '%. ' +
            'Based on ' + nights + ' estimated annual room nights, the projected annual spend is $' + annualSpend.setScale(0).toPlainString() + '.\n\n';

        r += getMarketEvents(mi.name);
        return r;
    }

    private static String genJustification(MktInfo mi, String name, Decimal stars, Decimal propRate, Decimal curRate, Decimal lastRate, Integer nights) {
        Decimal changePct = curRate > 0 ? (Math.abs(curRate - propRate) / curRate * 100).setScale(1) : 0;
        String tier = stars >= 4.0 ? 'upper upscale' : stars >= 3.5 ? 'upscale' : 'upper midscale';
        Decimal compAvg = mi.avgRate * (stars >= 4.0 ? 1.1 : 0.95);
        Decimal savings = (curRate - propRate) * nights;
        Decimal annualVal = propRate * nights;

        return 'Proposed rate of $' + propRate.intValue() + '/night represents a ' + changePct + '% ' +
            (propRate < curRate ? 'reduction' : 'increase') + ' from the current $' + curRate.intValue() + '/night (last year: $' + lastRate.intValue() + '). ' +
            'Market analysis of the ' + mi.name + ' ' + tier + ' segment supports this rate, with the competitive set averaging $' + compAvg.setScale(0).toPlainString() + '/night. ' +
            (savings > 0 ? 'Projected annual savings of $' + savings.setScale(0).toPlainString() + ' across ' + nights + ' room nights. ' : '') +
            'Total estimated annual value: $' + annualVal.setScale(0).toPlainString() + '.';
    }

    private static String genCompetitive(MktInfo mi, String name, String brand, Decimal stars, Decimal propRate, Boolean lra, Decimal comm) {
        String tier = stars >= 4.5 ? 'luxury' : stars >= 4.0 ? 'upper upscale' : stars >= 3.5 ? 'upscale' : 'upper midscale';
        Decimal compAvg = mi.avgRate * (stars >= 4.0 ? 1.1 : stars >= 3.5 ? 0.95 : 0.82);
        String vsComp = propRate < compAvg ?
            ((compAvg - propRate) / compAvg * 100).setScale(1) + '% below' :
            ((propRate - compAvg) / compAvg * 100).setScale(1) + '% above';
        Decimal qualIdx = (propRate / compAvg * 100).setScale(1);

        return '## Competitive Set \u2014 ' + name + '\n\n' +
            '### Market Position in ' + mi.name + '\n' +
            '- Comp set average (' + tier + '): $' + compAvg.setScale(0).toPlainString() + '/night\n' +
            '- Property rate vs. comp set: ' + vsComp + ' average\n' +
            '- STR Quality Index: ' + qualIdx + '\n' +
            '- Value ranking: ' + (propRate < compAvg ? 'Strong value positioning' : 'Premium positioning') + '\n\n' +
            '### Key Competitive Factors\n' +
            '- ' + brand + ' Honors loyalty integration and elite recognition\n' +
            '- ' + (lra ? 'Last Room Availability guaranteed \u2014 critical for peak-period access' : 'No LRA \u2014 limits availability during peak demand periods') + '\n' +
            '- ' + (comm >= 10 ? 'Strong commission at ' + comm.intValue() + '% supports TMC partner economics' : comm > 0 ? 'Standard commission at ' + comm.intValue() + '%' : 'Zero commission \u2014 net rate structure') + '\n' +
            '- Location advantage within ' + mi.name + ' submarket\n\n' +
            '### Recommendation\n' +
            (propRate < compAvg ?
                'Rate is well-positioned below competitive set average. Recommend proceeding if cancellation and blackout terms are acceptable.' :
                'Rate is above competitive set average. Consider negotiating LRA, enhanced cancellation flexibility, or value-add amenities to offset premium.');
    }

    // ── Market Events ──

    private static String getMarketEvents(String market) {
        if (market == 'Boston Metro') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **Boston Marathon (Apr 21):** +30-40% ADR surge. Blackout recommended for Back Bay and downtown.\n' +
                '- **Head of the Charles Regatta (Oct):** +15-20% ADR in Cambridge and Back Bay properties.\n' +
                '- **Graduation Season (May-Jun):** +20-30% ADR near universities. Extended blackout period.\n' +
                '- **Seafood Expo North America (Mar):** +10-15% ADR in Seaport District.\n' +
                '- **Holiday Season (Dec 20 - Jan 3):** Standard corporate blackout. Leisure-driven rates.\n' +
                '- **Rate Impact Summary:** Marathon and graduation season are the two peak periods. Book 4-6 weeks ahead for April-June.';
        }
        if (market == 'Miami-Fort Lauderdale') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **Art Basel Miami Beach (Dec 1-4):** +50-80% ADR in Miami Beach and Brickell. Full blackout recommended.\n' +
                '- **Ultra Music Festival (Mar):** +25-40% ADR downtown Miami.\n' +
                '- **Miami International Boat Show (Feb):** +15-25% ADR in downtown and Brickell.\n' +
                '- **Cruise Season (Nov-Apr):** Sustained 10-15% ADR elevation near PortMiami.\n' +
                '- **Hurricane Season (Jun-Nov):** Potential for displaced-person demand surges. Flexible terms critical.\n' +
                '- **Rate Impact Summary:** Art Basel is the single biggest rate driver. Book 8+ weeks ahead for December.';
        }
        if (market == 'Seattle Metro') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **PAX West (Sep):** +20-30% ADR in downtown Seattle. High demand from gaming industry.\n' +
                '- **Seafair / Blue Angels (Jul-Aug):** +15-20% ADR in downtown and waterfront properties.\n' +
                '- **Major Tech Conferences (May-Oct):** Periodic +15-25% ADR spikes during MS Build, AWS events.\n' +
                '- **Holiday Season (Dec 20 - Jan 3):** Standard blackout. Moderate leisure demand.\n' +
                '- **Rate Impact Summary:** Tech conference season drives most volatility. Bellevue properties see spillover during downtown events.';
        }
        if (market == 'Denver Metro') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **National Western Stock Show (Jan 11-26):** +20-30% ADR downtown and north Denver.\n' +
                '- **Great American Beer Festival (Oct):** +15-20% ADR downtown. Popular corporate entertainment event.\n' +
                '- **Outdoor Retailer Show (Jun):** +10-15% ADR in convention center area.\n' +
                '- **Ski Season Spillover (Dec-Mar):** Moderate weekend ADR increases for mountain-bound travelers.\n' +
                '- **Holiday Season (Dec 20 - Jan 3):** Standard blackout.\n' +
                '- **Rate Impact Summary:** Denver has predictable, moderate event impacts. Stock Show in January is the largest rate driver.';
        }
        if (market == 'Atlanta Metro') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **DragonCon (Sep 4-7):** +30-50% ADR in downtown Atlanta. Blackout recommended.\n' +
                '- **SEC Championship (Dec):** +25-35% ADR downtown. Mercedes-Benz Stadium events.\n' +
                '- **Atlanta Film Festival (Apr):** +10-15% ADR in Midtown.\n' +
                '- **Peach Bowl / College Football Playoff (Dec-Jan):** +40-60% ADR if hosted. Full blackout.\n' +
                '- **Holiday Season (Dec 20 - Jan 3):** Standard blackout.\n' +
                '- **Rate Impact Summary:** DragonCon and SEC Championship are the primary rate drivers. Downtown hotels see the most volatility.';
        }
        if (market == 'Washington DC Metro') {
            return '### Notable Events & Rate Impact (2026-2027)\n' +
                '- **Cherry Blossom Festival (Mar 20 - Apr 13):** +20-30% ADR citywide. Peak tourism overlap.\n' +
                '- **Fourth of July:** +30-40% ADR in National Mall-adjacent properties.\n' +
                '- **Major Political Conferences (AIPAC, CPAC):** +15-25% ADR during events.\n' +
                '- **Inauguration (if applicable):** +50-100% ADR. Full blackout.\n' +
                '- **Holiday Season (Dec 20 - Jan 3):** Below-average demand. Government shutdown risk factor.\n' +
                '- **Rate Impact Summary:** Cherry Blossom Festival is the most predictable peak. Political calendar creates unpredictable spikes.';
        }
        return '### Notable Events & Rate Impact\n- No major market-specific events identified.\n- Standard seasonal patterns apply.';
    }
}