public with sharing class MembershipInvoiceController {

    public class InvoiceRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String documentNumber;
        @AuraEnabled public Date invoiceDate;
        @AuraEnabled public String invoiceDateLabel;
        @AuraEnabled public Decimal totalAmount;
        @AuraEnabled public String amountLabel;
        @AuraEnabled public String statusApi;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public String summaryLine;
        @AuraEnabled public String billingPeriodLabel;
    }

    public class ContractSnapshot {
        @AuraEnabled public String membershipNumber;
        @AuraEnabled public String memberName;
        @AuraEnabled public String homeClubName;
        @AuraEnabled public String tierLabel;
        @AuraEnabled public String statusLabel;
        @AuraEnabled public String accessScopeNarrative;
        @AuraEnabled public String billingAgreementLabel;
        @AuraEnabled public String contractLanguageLabel;
        @AuraEnabled public String currentRateDisplay;
        @AuraEnabled public String duesStatusLabel;
        @AuraEnabled public String memberSinceLabel;
        @AuraEnabled public String promoLine;
        @AuraEnabled public String exhibitClauseLine;
        @AuraEnabled public String documentFooterLine;
    }

    @AuraEnabled(cacheable=true)
    public static List<InvoiceRow> getRecentInvoices(Id membershipId, Integer rowLimit) {
        if (membershipId == null) {
            return new List<InvoiceRow>();
        }
        Integer lim = rowLimit != null && rowLimit > 0 ? Math.min(rowLimit, 24) : 8;

        List<Membership_Invoice__c> rows = [
            SELECT Id, Name, Invoice_Date__c, Total_Amount__c, Status__c, Summary_Line__c, Billing_Period_Label__c
            FROM Membership_Invoice__c
            WHERE Membership__c = :membershipId
            ORDER BY Invoice_Date__c DESC, CreatedDate DESC
            LIMIT :lim
        ];

        List<InvoiceRow> out = new List<InvoiceRow>();
        for (Membership_Invoice__c inv : rows) {
            InvoiceRow r = new InvoiceRow();
            r.id = inv.Id;
            r.documentNumber = inv.Name;
            r.invoiceDate = inv.Invoice_Date__c;
            r.invoiceDateLabel =
                inv.Invoice_Date__c != null
                    ? Datetime.newInstance(
                              inv.Invoice_Date__c.year(),
                              inv.Invoice_Date__c.month(),
                              inv.Invoice_Date__c.day()
                          )
                          .format('MMM d, yyyy')
                    : '';
            r.totalAmount = inv.Total_Amount__c;
            r.amountLabel =
                inv.Total_Amount__c != null ? '$' + String.valueOf(inv.Total_Amount__c.setScale(2)) : '';
            r.statusApi = inv.Status__c;
            r.statusLabel = friendlyInvoiceStatus(inv.Status__c);
            r.summaryLine = inv.Summary_Line__c;
            r.billingPeriodLabel = inv.Billing_Period_Label__c;
            out.add(r);
        }
        return out;
    }

    @AuraEnabled(cacheable=true)
    public static ContractSnapshot getContractSnapshot(Id membershipId) {
        ContractSnapshot out = new ContractSnapshot();
        if (membershipId == null) {
            return out;
        }

        List<Membership__c> rows = [
            SELECT Id, Name, Tier_Definition__r.Name, Tier_Definition__r.Tier_Code__c, Status__c, Start_Date__c, Current_Monthly_Rate__c, Dues_Current__c,
                   Promo_Code_Used__c, Contract_Language__c, Billing_Agreement__c,
                   Location__r.Name, Contact__r.Name
            FROM Membership__c
            WHERE Id = :membershipId
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            return out;
        }
        Membership__c m = rows[0];

        out.membershipNumber = m.Name;
        out.memberName = m.Contact__r != null ? m.Contact__r.Name : '';
        out.homeClubName = m.Location__r != null ? m.Location__r.Name : '—';
        out.tierLabel = m.Tier_Definition__r != null ? m.Tier_Definition__r.Name : '';
        out.statusLabel = m.Status__c != null ? m.Status__c.replace('_', ' ') : '';
        out.accessScopeNarrative = accessNarrativeForTier(
            m.Tier_Definition__r != null ? m.Tier_Definition__r.Tier_Code__c : null
        );
        out.billingAgreementLabel = billingAgreementDisplay(m.Billing_Agreement__c);
        out.contractLanguageLabel = contractLanguageDisplay(m.Contract_Language__c);
        out.currentRateDisplay =
            m.Current_Monthly_Rate__c != null
                ? '$' + String.valueOf(m.Current_Monthly_Rate__c.setScale(2)) + ' / mo'
                : '—';
        out.duesStatusLabel =
            m.Dues_Current__c == false ? 'Dues not current · access may be restricted' : 'Dues current · access active per policy';
        out.memberSinceLabel =
            m.Start_Date__c != null
                ? Datetime.newInstance(m.Start_Date__c.year(), m.Start_Date__c.month(), m.Start_Date__c.day()).format(
                      'MMM d, yyyy'
                  )
                : '';
        out.promoLine =
            String.isNotBlank(m.Promo_Code_Used__c)
                ? 'Promotional enrollment code on file: ' + m.Promo_Code_Used__c + '.'
                : '';
        out.exhibitClauseLine =
            'Member acknowledges club rules, safety policies, and billing terms as published in the member handbook.';
        out.documentFooterLine =
            'Document preview · summary only · executed agreement may include additional riders & exhibits.';
        return out;
    }

    private static String accessNarrativeForTier(String tier) {
        if (tier == null) {
            return '';
        }
        Map<String, String> m = new Map<String, String>{
            'Access' => 'Home club access at your enrolled location; digital services per tier.',
            'Select' => 'Home club + regional visits; studio classes included per catalog.',
            'Premier' => 'Expanded regional network; priority booking & enhanced wellness partners.',
            'Corporate' => 'Corporate-sponsored enrollment; reporting package for employer sponsors.'
        };
        return m.containsKey(tier) ? m.get(tier) : tier.replace('_', ' ');
    }

    private static String billingAgreementDisplay(String api) {
        if (String.isBlank(api)) {
            return 'Monthly billing · method on file';
        }
        Map<String, String> m = new Map<String, String>{
            'Monthly_Autopay_Card' => 'Monthly · autopay (card on file)',
            'Monthly_Invoice_Email' => 'Monthly · invoice delivered by email',
            'Corporate_Payroll_Deduction' => 'Corporate · payroll deduction',
            'Annual_Prepaid' => 'Annual · prepaid'
        };
        return m.containsKey(api) ? m.get(api) : api.replace('_', ' ');
    }

    private static String contractLanguageDisplay(String api) {
        if (String.isBlank(api)) {
            return 'English (United States)';
        }
        Map<String, String> m = new Map<String, String>{
            'English_United_States' => 'English (United States) · governing contract text',
            'Spanish_United_States' => 'Spanish (United States) · governing contract text',
            'French_Canada' => 'French (Canada) · governing contract text'
        };
        return m.containsKey(api) ? m.get(api) : api.replace('_', ' ');
    }

    private static String friendlyInvoiceStatus(String api) {
        if (api == null) {
            return '';
        }
        Map<String, String> m = new Map<String, String>{
            'Paid' => 'Paid',
            'Open' => 'Open',
            'Past_Due' => 'Past due',
            'Credited' => 'Credited'
        };
        return m.containsKey(api) ? m.get(api) : api.replace('_', ' ');
    }
}
