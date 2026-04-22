import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getLineItem from '@salesforce/apex/HotelLineItemController.getLineItem';
import updateNegotiationStatus from '@salesforce/apex/HotelLineItemController.updateNegotiationStatus';

/** Parent RFP must be Distributed for Activity Timeline tab (see RFP__c.Status__c). */
const RFP_STATUS_DISTRIBUTED = 'Distributed';

const LABEL_AGENT = 'Agentforce SDR Agent';
const LABEL_HOTEL = 'Property Sales Director';

/**
 * Static Activity Timeline sample content for executive-facing presentations (edit copy here).
 * Placeholders: {{client}}, {{hotel}}, {{proposedRate}}, {{market}}, {{estNights}}, {{lastYearRate}},
 * {{directorName}}, {{directorFirstName}}, {{agentName}}.
 */
const TIMELINE_EVENT_TEMPLATES = [
    {
        id: 'tl_01',
        senderType: 'agent',
        iconName: 'utility:automate',
        title: 'No response detected after 48 hours',
        preview: 'Agentforce SDR Agent enrolled {{client}} into a reminder cadence to help ensure a timely response.',
        timestampIso: '2026-04-16T16:10:00.000Z',
        badgeLabel: 'Automated',
        badgeVariant: 'info',
        thread: [
            {
                kind: 'activity',
                headline: 'UPDATE',
                summary: 'Agentforce SDR Agent enrolled {{client}} into a reminder cadence to help ensure a timely response from the Property Sales Director at {{hotel}}.',
                reason: 'No response was received within 48 hours of the initial outreach.',
                nextStep: 'A reminder email will be sent automatically as part of the follow-up cadence.'
            }
        ]
    },
    {
        id: 'tl_02',
        senderType: 'agent',
        iconName: 'utility:email',
        title: 'Reminder email sent to Property Sales Director',
        preview: 'Follow-up sent on the {{client}} corporate rate at {{hotel}} with an invitation to ask questions.',
        timestampIso: '2026-04-16T16:25:00.000Z',
        badgeLabel: 'Reminder',
        badgeVariant: 'info',
        thread: [
            {
                from: '{{agentName}}',
                to: '{{directorName}}',
                subject: 'Following Up – {{client}} Corporate Rate at {{hotel}}',
                sentAtIso: '2026-04-16T16:25:00.000Z',
                body: 'Hi {{directorFirstName}},\n\nI wanted to follow up regarding the {{client}} corporate rate for {{hotel}}.\n\nWe recently shared a proposed corporate rate of {{proposedRate}} and wanted to see if you had any questions regarding expected room-night volume, travel patterns, peak dates, or rate structure.\n\nWe would be happy to work with you to ensure the rate is positioned for success.\n\nPlease let me know if you would like any additional details.\n\nBest regards,\n{{agentName}}'
            }
        ]
    },
    {
        id: 'tl_03',
        senderType: 'hotel',
        iconName: 'utility:company',
        title: 'Property Sales Director asked about expected room-night volume',
        preview: 'Reply received on room-night volume and weekday versus weekend travel for {{client}} at {{hotel}}.',
        timestampIso: '2026-04-17T10:15:00.000Z',
        badgeLabel: 'Question',
        badgeVariant: 'warning',
        thread: [
            {
                from: '{{directorName}}',
                to: '{{agentName}}',
                subject: 'Re: Following Up – {{client}} Corporate Rate at {{hotel}}',
                sentAtIso: '2026-04-17T10:15:00.000Z',
                body: 'Hi,\n\nThank you for following up. Can you please clarify the expected annual room-night volume for {{client}} at {{hotel}}, and whether most stays are expected during weekdays versus weekends? We want to align our revenue management planning with how you expect travel to fall across the year in {{market}}.\n\nBest regards,\n{{directorName}}'
            }
        ]
    },
    {
        id: 'tl_04',
        senderType: 'agent',
        iconName: 'utility:automate',
        title: 'Agentforce SDR Agent shared projected volume details',
        preview: 'Reply with projected nights, weekday and weekend mix, and how blackout periods are usually handled.',
        timestampIso: '2026-04-17T10:42:00.000Z',
        badgeLabel: 'Response',
        badgeVariant: 'success',
        thread: [
            {
                from: '{{agentName}}',
                to: '{{directorName}}',
                subject: 'Re: Following Up – {{client}} Corporate Rate at {{hotel}}',
                sentAtIso: '2026-04-17T10:42:00.000Z',
                body: 'Hi {{directorFirstName}},\n\nThank you for the question. For {{client}} at {{hotel}}, we are currently using roughly {{estNights}} room nights annually as a working estimate based on the information provided with the corporate rate request. In similar corporate rate agreements across {{market}}, we typically see a larger share of weekday nights, with weekends still contributing a meaningful portion of the total.\n\nPeak weeks in this market can be compressed, and we expect the pattern for {{client}} to look like other accounts of comparable size rather than an even spread across every week of the year.\n\nOn blackout and high-demand dates, the corporate rate is intended to be attractive for the core year, while still giving {{hotel}} a practical way to protect inventory when demand is unusually high. If you would like to walk through the assumptions together, we can schedule a brief call at your convenience.\n\nBest regards,\n{{agentName}}'
            }
        ]
    },
    {
        id: 'tl_05',
        senderType: 'hotel',
        iconName: 'utility:company',
        title: 'Property Sales Director asked about peak season pricing flexibility',
        preview: 'Questions received on peak-season pricing, blackout dates, and breakfast for the {{client}} corporate rate.',
        timestampIso: '2026-04-17T15:30:00.000Z',
        badgeLabel: 'Question',
        badgeVariant: 'warning',
        thread: [
            {
                from: '{{directorName}}',
                to: '{{agentName}}',
                subject: 'Re: Following Up – {{client}} Corporate Rate at {{hotel}}',
                sentAtIso: '2026-04-17T15:30:00.000Z',
                body: 'Hi,\n\nWe appreciate the detail on volume. As we think about peak convention weeks and major citywide events in {{market}}, can we increase this by four percent during peak season while keeping {{proposedRate}} for the remainder of the year? We would also like to understand how blackout dates are expected to work in practice, and whether breakfast can be positioned as optional rather than bundled for {{client}}.\n\nThank you,\n{{directorName}}'
            }
        ]
    },
    {
        id: 'tl_06',
        senderType: 'agent',
        iconName: 'utility:automate',
        title: 'Agentforce SDR Agent responded with pricing guidance',
        preview: 'Reply on peak-season flexibility, blackout dates, breakfast, and historical rate context for {{client}}.',
        timestampIso: '2026-04-17T16:05:00.000Z',
        badgeLabel: 'Response',
        badgeVariant: 'success',
        thread: [
            {
                from: '{{agentName}}',
                to: '{{directorName}}',
                subject: 'Re: Following Up – {{client}} Corporate Rate at {{hotel}}',
                sentAtIso: '2026-04-17T16:05:00.000Z',
                body: 'Hi {{directorFirstName}},\n\nThank you for the clear questions. For {{client}} in {{market}}, peak weeks are often handled with a small, transparent adjustment to the corporate rate during defined high-demand windows, rather than a different nightly structure for every date on the calendar. A four percent adjustment during those peak periods is a reasonable topic to discuss when it is paired with clearly defined dates and a simple experience for guests at check-in.\n\nOn blackout dates, the goal is to protect {{hotel}} when demand is exceptionally strong, while keeping the corporate rate easy for {{client}} travelers to use throughout the rest of the year. On breakfast, many corporate rate agreements use a clean nightly rate and allow travelers to add breakfast separately; we can describe that approach clearly for your finance and front office teams. Where it helps the discussion, we can also reference prior-year production around {{lastYearRate}} as background on how this account has historically traveled, without treating that figure as a forecast.\n\nBest regards,\n{{agentName}}'
            }
        ]
    },
    {
        id: 'tl_07',
        senderType: 'agent',
        iconName: 'utility:email',
        title: 'Follow-up email sent to Property Sales Director',
        preview: 'Closing note on the {{client}} corporate rate thread at {{hotel}} with an open invitation to reply.',
        timestampIso: '2026-04-18T09:00:00.000Z',
        badgeLabel: 'Email',
        badgeVariant: 'info',
        thread: [
            {
                from: '{{agentName}}',
                to: '{{directorName}}',
                subject: 'Next steps – {{client}} corporate rate at {{hotel}}',
                sentAtIso: '2026-04-18T09:00:00.000Z',
                body: 'Hi {{directorFirstName}},\n\nI wanted to confirm that our previous note addressed your questions on room-night volume, peak-season pricing, blackout dates, and breakfast. If anything still needs clarification, please reply and we will pick it up from here.\n\nThank you for your time and partnership.\n\nBest regards,\n{{agentName}}'
            }
        ]
    }
];

function interpolate(str, ctx) {
    if (!str) return '';
    return str.replace(/\{\{(\w+)\}\}/g, (match, key) => (ctx[key] !== undefined && ctx[key] !== null ? String(ctx[key]) : match));
}

const STATUS_STEPS = [
    'New',
    'Research Complete',
    'Proposed',
    'Sent to Hotel',
    'Under Hotel Review',
    'Accepted',
    'Finalized'
];

/** Popover fallback when record or proposed rate is not available. */
const PRICING_BREAKDOWN_FALLBACK = [
    { id: 'rt_sk', roomType: 'Standard King', proposedRate: '$179', mix: '45%' },
    { id: 'rt_sq', roomType: 'Standard Queen', proposedRate: '$184', mix: '25%' },
    { id: 'rt_dq', roomType: 'Double Queen', proposedRate: '$189', mix: '20%' },
    { id: 'rt_ck', roomType: 'Corner King', proposedRate: '$205', mix: '10%' }
];

export default class HotelLineItemRecord extends NavigationMixin(LightningElement) {
    @api recordId;
    @api maxWidth = '100%';
    @api minHeight = 'auto';

    record;
    error;
    isLoading = true;
    showRulesPanel = false;
    showActionModal = false;
    actionType = '';
    responseNotes = '';
    isProcessing = false;

    /** Which timeline row has its message thread expanded (null = none). */
    expandedTimelineEventId = null;

    statusSteps = STATUS_STEPS;

    showRoomPricingPopover = false;
    _pricingPopoverHoverLeaveTimer;
    _pricingPopoverGlobalsAttached = false;

    connectedCallback() {
        if (!this.recordId) {
            const match = window.location.pathname.match(/Hotel_RFP_Line_Item__c\/([a-zA-Z0-9]{15,18})/);
            if (match) {
                this.recordId = match[1];
            }
        }
    }

    disconnectedCallback() {
        this.detachPricingPopoverGlobalListeners();
        this.clearPricingPopoverHoverTimer();
    }

    @wire(getLineItem, { recordId: '$recordId' })
    wiredRecord({ error, data }) {
        if (data) {
            this.record = data;
            this.error = undefined;
            this.isLoading = false;
            this.expandedTimelineEventId = null;
        } else if (error) {
            this.error = error;
            this.record = undefined;
            this.isLoading = false;
            this.expandedTimelineEventId = null;
        }
    }

    get currentStatusIndex() {
        if (!this.record) return 0;
        const status = this.record.Negotiation_Status__c;
        if (status === 'Amended') return STATUS_STEPS.indexOf('Under Hotel Review');
        if (status === 'Rejected') return STATUS_STEPS.indexOf('Under Hotel Review');
        const idx = STATUS_STEPS.indexOf(status);
        return idx >= 0 ? idx : 0;
    }

    get pathSteps() {
        return STATUS_STEPS.map((step, index) => {
            const currentIdx = this.currentStatusIndex;
            let stepClass = 'path-step';
            if (index < currentIdx) stepClass += ' path-step_complete';
            else if (index === currentIdx) stepClass += ' path-step_current';
            else stepClass += ' path-step_incomplete';

            if (this.record) {
                const status = this.record.Negotiation_Status__c;
                if (index === currentIdx && (status === 'Rejected')) {
                    stepClass += ' path-step_error';
                }
                if (index === currentIdx && (status === 'Amended')) {
                    stepClass += ' path-step_warning';
                }
            }
            return { label: step, class: stepClass, key: step };
        });
    }

    get proposedRate() {
        return this.record?.Proposed_Rate__c;
    }

    get currentRate() {
        return this.record?.Current_Rate__c;
    }

    get lastYearRate() {
        return this.record?.Last_Year_Rate__c;
    }

    get rateChangePercent() {
        if (!this.record?.Proposed_Rate__c || !this.record?.Last_Year_Rate__c) return null;
        const change = ((this.record.Proposed_Rate__c - this.record.Last_Year_Rate__c) / this.record.Last_Year_Rate__c) * 100;
        return change.toFixed(1);
    }

    get rateChangeClass() {
        const pct = parseFloat(this.rateChangePercent);
        if (pct > 0) return 'rate-change rate-change_up';
        if (pct < 0) return 'rate-change rate-change_down';
        return 'rate-change';
    }

    get rateChangeLabel() {
        const pct = this.rateChangePercent;
        if (!pct) return '';
        const num = parseFloat(pct);
        return (num > 0 ? '+' : '') + pct + '% vs Last Year';
    }

    get hotelName() {
        return this.record?.Hotel_Name__c || '';
    }

    get hotelBrand() {
        return this.record?.Hotel_Brand__c || '';
    }

    get starRatingDisplay() {
        if (!this.record?.Star_Rating__c) return '';
        const full = Math.floor(this.record.Star_Rating__c);
        const half = this.record.Star_Rating__c % 1 >= 0.5;
        let stars = '★'.repeat(full);
        if (half) stars += '½';
        return stars;
    }

    get fullAddress() {
        if (!this.record) return '';
        const parts = [
            this.record.Hotel_Address__c,
            this.record.Hotel_City__c,
            this.record.Hotel_State__c,
            this.record.Hotel_Postal_Code__c
        ].filter(Boolean);
        return parts.join(', ');
    }

    get negotiationStatus() {
        return this.record?.Negotiation_Status__c || '';
    }

    get statusBadgeClass() {
        const status = this.negotiationStatus;
        let base = 'status-badge';
        if (status === 'Accepted' || status === 'Finalized') return base + ' status-badge_success';
        if (status === 'Rejected') return base + ' status-badge_error';
        if (status === 'Amended') return base + ' status-badge_warning';
        if (status === 'Under Hotel Review' || status === 'Sent to Hotel') return base + ' status-badge_info';
        return base + ' status-badge_default';
    }

    get rfpName() {
        return this.record?.RFP__r?.Name || '';
    }

    get clientName() {
        return this.record?.RFP__r?.Account__r?.Name || '';
    }

    get estimatedRoomNights() {
        return this.record?.Estimated_Room_Nights__c;
    }

    get estimatedRevenue() {
        return this.record?.Estimated_Revenue__c;
    }

    get deepResearchSummary() {
        return this.record?.Deep_Research_Summary__c || '';
    }

    get hasDeepResearch() {
        return !!this.record?.Deep_Research_Summary__c;
    }

    get rfpStatus() {
        return this.record?.RFP__r?.Status__c || '';
    }

    get showActivityTimeline() {
        return this.rfpStatus === RFP_STATUS_DISTRIBUTED;
    }

    get proposedRateFormatted() {
        const v = this.record?.Proposed_Rate__c;
        if (v == null || v === '') return '—';
        try {
            return new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(v);
        } catch {
            return `$${v}`;
        }
    }

    /** Footer line for pricing popover; matches hero Proposed Rate. */
    get weightedAverageProposedFooter() {
        return `Weighted Average Proposed Rate: ${this.proposedRateFormatted}`;
    }

    /**
     * Room-type mix table: the line item's room type uses the same rate as the page;
     * other types are scaled so the weighted average matches Proposed_Rate__c.
     */
    get pricingBreakdownRows() {
        const NAMES = ['Standard King', 'Standard Queen', 'Double Queen', 'Corner King'];
        const BASE = [179, 184, 189, 205];
        const W = [0.45, 0.25, 0.2, 0.1];

        if (!this.record) {
            return PRICING_BREAKDOWN_FALLBACK;
        }
        const P = Number(this.proposedRate);
        if (!Number.isFinite(P)) {
            return PRICING_BREAKDOWN_FALLBACK;
        }

        const roomRaw = this.record.Room_Type__c;
        const room =
            roomRaw != null && String(roomRaw).trim() !== '' ? String(roomRaw).trim() : NAMES[0];
        let mi = NAMES.findIndex((n) => n.toLowerCase() === room.toLowerCase());
        if (mi < 0) {
            mi = 0;
        }

        const rates = [0, 0, 0, 0];
        rates[mi] = Math.round(P);
        let sumOtherWB = 0;
        for (let i = 0; i < 4; i++) {
            if (i !== mi) {
                sumOtherWB += W[i] * BASE[i];
            }
        }
        const targetOther = P * (1 - W[mi]);
        const k = sumOtherWB > 0 ? targetOther / sumOtherWB : 1;
        for (let i = 0; i < 4; i++) {
            if (i !== mi) {
                rates[i] = Math.round(k * BASE[i]);
            }
        }
        for (let iter = 0; iter < 5; iter++) {
            let wSum = 0;
            for (let i = 0; i < 4; i++) {
                wSum += W[i] * rates[i];
            }
            const drift = P - wSum;
            if (Math.abs(drift) < 0.01) {
                break;
            }
            const j = [3, 2, 1, 0].find((idx) => idx !== mi) ?? 1;
            rates[j] = Math.round(rates[j] + drift / W[j]);
        }

        return NAMES.map((name, i) => ({
            id: `rt_${i}`,
            roomType: i === mi ? room : name,
            proposedRate: i === mi ? this.proposedRateFormatted : this._formatUsdInteger(rates[i]),
            mix: `${Math.round(W[i] * 100)}%`
        }));
    }

    _formatUsdInteger(n) {
        try {
            return new Intl.NumberFormat(undefined, {
                style: 'currency',
                currency: 'USD',
                maximumFractionDigits: 0
            }).format(n);
        } catch {
            return `$${n}`;
        }
    }

    get lastYearRateFormatted() {
        const v = this.record?.Last_Year_Rate__c;
        if (v == null || v === '') return '—';
        try {
            return new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(v);
        } catch {
            return `$${v}`;
        }
    }

    get timelineContext() {
        const r = this.record;
        const nights = r?.Estimated_Room_Nights__c;
        return {
            client: r?.RFP__r?.Account__r?.Name || 'Client',
            hotel: r?.Hotel_Name__c || 'Hotel',
            proposedRate: this.proposedRateFormatted,
            negotiationStatus: r?.Negotiation_Status__c || '—',
            rfpStatus: this.rfpStatus || '—',
            market: r?.Hotel_Market__c || '—',
            estNights: nights != null ? String(nights) : '—',
            lastYearRate: this.lastYearRateFormatted,
            agentName: LABEL_AGENT,
            directorName: 'Sarah Kim, Property Sales Director',
            directorFirstName: 'Sarah'
        };
    }

    get timelineEvents() {
        if (!this.record || !this.showActivityTimeline) return [];
        const ctx = this.timelineContext;
        const exp = this.expandedTimelineEventId;
        return TIMELINE_EVENT_TEMPLATES.map((ev) => {
            const expanded = exp === ev.id;
            const base = ev.senderType === 'agent' ? 'af-timeline__row af-timeline__row_agent' : 'af-timeline__row af-timeline__row_hotel';
            const firstThread = (ev.thread || [])[0];
            const isActivityPanel = firstThread?.kind === 'activity';
            return {
                ...ev,
                title: interpolate(ev.title, ctx),
                preview: interpolate(ev.preview, ctx),
                rowClass: expanded ? `${base} af-timeline__row_is-expanded` : base,
                senderLabel: ev.senderType === 'agent' ? LABEL_AGENT : LABEL_HOTEL,
                badgeClass: `af-badge af-badge_${ev.badgeVariant}`,
                isExpanded: expanded,
                expandedHeaderLabel: isActivityPanel ? 'Activity update' : 'Email conversation',
                thread: (ev.thread || []).slice(0, 1).map((m, i) => {
                    if (m.kind === 'activity') {
                        return {
                            key: `${ev.id}_t${i}`,
                            isActivity: true,
                            isEmail: false,
                            headline: interpolate(m.headline, ctx),
                            summary: interpolate(m.summary, ctx),
                            reason: interpolate(m.reason, ctx),
                            nextStep: interpolate(m.nextStep, ctx)
                        };
                    }
                    return {
                        key: `${ev.id}_t${i}`,
                        isActivity: false,
                        isEmail: true,
                        from: interpolate(m.from, ctx),
                        to: interpolate(m.to, ctx),
                        subject: interpolate(m.subject, ctx),
                        sentAtIso: interpolate(m.sentAtIso, ctx),
                        body: interpolate(m.body, ctx)
                    };
                })
            };
        });
    }

    handleOpenThread(event) {
        const id = event.currentTarget?.dataset?.id;
        if (!id) return;
        this.expandedTimelineEventId = this.expandedTimelineEventId === id ? null : id;
    }

    handleTimelineKeydown(event) {
        if (event.key !== 'Enter' && event.key !== ' ') return;
        event.preventDefault();
        this.handleOpenThread(event);
    }

    handleCloseThreadPanel(event) {
        event?.stopPropagation?.();
        this.expandedTimelineEventId = null;
    }

    get rateJustification() {
        return this.record?.Rate_Justification__c || '';
    }

    get competitiveAnalysis() {
        return this.record?.Competitive_Analysis__c || '';
    }

    get formattedCompetitive() {
        return this.markdownToHtml(this.competitiveAnalysis);
    }

    get canTakeAction() {
        const status = this.record?.Negotiation_Status__c;
        return status === 'Under Hotel Review' || status === 'Sent to Hotel' || status === 'Proposed';
    }

    get actionModalTitle() {
        const titles = {
            accept: 'Accept Proposed Rate',
            reject: 'Reject Proposed Rate',
            amend: 'Request Amendment'
        };
        return titles[this.actionType] || 'Update Status';
    }

    get actionModalVariant() {
        if (this.actionType === 'accept') return 'success';
        if (this.actionType === 'reject') return 'destructive';
        return 'brand';
    }

    get responseNotesPlaceholder() {
        const placeholders = {
            accept: 'Optional: Add any notes about the acceptance...',
            reject: 'Please provide a reason for rejecting the proposed rate...',
            amend: 'Describe the amendments you are requesting...'
        };
        return placeholders[this.actionType] || '';
    }

    get formattedResearch() {
        return this.markdownToHtml(this.deepResearchSummary);
    }

    markdownToHtml(md) {
        if (!md) return '';
        let html = md;
        html = html.replace(/^### (.+)$/gm, '<h4 style="margin:1rem 0 0.375rem;font-size:0.8125rem;font-weight:700;text-transform:uppercase;letter-spacing:0.3px;color:#706e6b;">$1</h4>');
        html = html.replace(/^## (.+)$/gm, '<h3 style="margin:1.25rem 0 0.5rem;font-size:1rem;font-weight:700;color:#181818;">$1</h3>');
        html = html.replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');
        html = html.replace(/^- (.+)$/gm, '<li style="margin:0.125rem 0;margin-left:1rem;">$1</li>');
        html = html.replace(/\n/g, '<br/>');
        return html;
    }

    // ── RFP Requirements Table ──

    get containerStyle() {
        let s = this.maxWidth ? `max-width:${this.maxWidth};margin:0 auto;` : '';
        if (this.minHeight && this.minHeight !== 'auto') s += `min-height:${this.minHeight};`;
        return s;
    }

    get rfpRequirements() {
        const r = this.record;
        if (!r) return [];

        const hasProposed = !!r.Proposed_Rate__c;
        const hasResearch = !!r.Deep_Research_Summary__c;

        return [
            { code: 'PROPCODE', module: 'PB', description: 'Client (or client vendor) designated property code', value: r.CVENT_Property_Code__c || '', requirement: 'NO CHANGE' },
            { code: 'INTERNALHOTELCODE', module: 'PB', description: 'Internal hotel reference code assigned by chain or parent company', value: r.Internal_Hotel_Code__c || '', requirement: 'NO CHANGE' },
            { code: 'PROPNAME', module: 'PB', description: 'Hotel Name', value: r.Hotel_Name__c || '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'PROPADD1', module: 'PB', description: 'Hotel Street Address, Line 1', value: r.Hotel_Address__c || '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'PROPCITY', module: 'PB', description: 'Hotel City Name', value: r.Hotel_City__c || '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'PROPSTATEPROV', module: 'PB', description: 'Two character U.S. state or Canadian province abbreviation', value: r.Hotel_State__c || '', requirement: 'NO CHANGE' },
            { code: 'PROPCOUNTRY', module: 'PB', description: 'Full country name', value: r.Hotel_Country__c || '', requirement: 'NO CHANGE' },
            { code: 'PROPPOSTCODE', module: 'PB', description: 'Hotel Postal Code or Zip Code', value: r.Hotel_Postal_Code__c || '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'MAINPHONE', module: 'PB', description: 'Main phone local number', value: r.Hotel_Phone__c || '', requirement: 'NO CHANGE' },
            { code: 'MKT_TIER', module: 'PB', description: 'Smith Travel Research market tier/price segment for your hotel', value: this.getMarketTier(), requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'NUMROOMS', module: 'PB', description: 'Total number of guest rooms (including suites)', value: '', requirement: 'NO CHANGE' },
            { code: 'PROPOVERVIEW', module: 'PB', description: 'Brief overview of the property', value: '', requirement: 'NO CHANGE' },
            { code: 'DISABCOMPLY', module: 'PB', description: 'Does hotel comply with all local and national disability laws?', value: '', requirement: hasResearch ? 'NEW' : 'NO CHANGE' },
            { code: 'NUMDISABL', module: 'PB', description: 'Total number of rooms for people with physical disabilities', value: '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'RM_SRV_AVL', module: 'PB', description: 'Is Room Service available? (Y or N)', value: '', requirement: 'NO CHANGE' },
            { code: 'CONVENENCE_FOOD', module: 'PB', description: 'Is there a food outlet that serves food to take away?', value: '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'BUS_CENTER', module: 'PB', description: 'On-site Business Center? (Y or N)', value: '', requirement: 'NO CHANGE' },
            { code: 'FRNT_DESK', module: 'PB', description: 'Front Desk hours (24h clock format)', value: '', requirement: 'NO CHANGE' },
            { code: 'RATE_NET_GROSS', module: 'RT', description: 'Rate quoted net or gross of commission', value: hasProposed ? 'GROSS' : '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'RATE_1PERSON', module: 'RT', description: 'Single occupancy rate for room type', value: hasProposed ? String(r.Proposed_Rate__c) : '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'LAST_ROOM_AVAIL', module: 'RT', description: 'Last Room Availability offered at this rate?', value: r.Last_Room_Availability__c ? 'Y' : 'N', requirement: 'NO CHANGE' },
            { code: 'BLACKOUT_DATES', module: 'RT', description: 'Blackout dates when rate is not available', value: r.Blackout_Dates__c || '', requirement: hasResearch ? 'AMENDED' : 'NO CHANGE' },
            { code: 'CANCEL_POLICY', module: 'RT', description: 'Cancellation policy details', value: r.Cancellation_Policy__c || '', requirement: hasProposed ? 'AMENDED' : 'NO CHANGE' },
            { code: 'COMMISSION', module: 'RT', description: 'Commission percentage on rate', value: r.Commission_Percentage__c ? r.Commission_Percentage__c + '%' : '', requirement: 'NO CHANGE' }
        ].map(item => ({
            ...item,
            requirementClass: item.requirement === 'AMENDED' ? 'req-badge req-badge_amended' :
                              item.requirement === 'NEW' ? 'req-badge req-badge_new' :
                              'req-badge req-badge_nochange'
        }));
    }

    getMarketTier() {
        const rating = this.record?.Star_Rating__c;
        if (!rating) return '';
        if (rating >= 4.5) return 'L';
        if (rating >= 4) return 'UU';
        if (rating >= 3.5) return 'U';
        if (rating >= 3) return 'UM';
        return 'M';
    }

    get requirementStats() {
        const reqs = this.rfpRequirements;
        const amended = reqs.filter(r => r.requirement === 'AMENDED').length;
        const newReqs = reqs.filter(r => r.requirement === 'NEW').length;
        return { total: reqs.length, amended, new: newReqs, noChange: reqs.length - amended - newReqs };
    }

    get hasRequirements() {
        return this.rfpRequirements.length > 0;
    }

    // ── Rules Panel Getters ──

    get amenitiesList() {
        if (!this.record?.Amenities_Included__c) return [];
        return this.record.Amenities_Included__c.split(';').map(a => ({ label: a.trim(), key: a.trim() }));
    }

    get blackoutDates() {
        return this.record?.Blackout_Dates__c || 'None specified';
    }

    get cancellationPolicy() {
        return this.record?.Cancellation_Policy__c || 'Not specified';
    }

    get noShowPolicy() {
        return this.record?.No_Show_Policy__c || 'Not specified';
    }

    get minNightCommitment() {
        return this.record?.Min_Night_Commitment__c;
    }

    get lastRoomAvailability() {
        return this.record?.Last_Room_Availability__c ? 'Yes — Guaranteed' : 'No';
    }

    get lraClass() {
        return this.record?.Last_Room_Availability__c ? 'rule-value rule-value_positive' : 'rule-value rule-value_negative';
    }

    get commissionPercentage() {
        return this.record?.Commission_Percentage__c;
    }

    get earlyDepartureFee() {
        return this.record?.Early_Departure_c;
    }

    get paymentTerms() {
        return this.record?.Payment_Terms__c || 'Not specified';
    }

    get roomType() {
        return this.record?.Room_Type__c || '';
    }

    get rateValidFrom() {
        return this.record?.Rate_Valid_From__c;
    }

    get rateValidTo() {
        return this.record?.Rate_Valid_To__c;
    }

    // ── Event Handlers ──

    handleToggleRules() {
        this.showRulesPanel = !this.showRulesPanel;
    }

    handleCloseRules() {
        this.showRulesPanel = false;
    }

    handleAccept() {
        this.actionType = 'accept';
        this.responseNotes = '';
        this.showActionModal = true;
    }

    handleReject() {
        this.actionType = 'reject';
        this.responseNotes = '';
        this.showActionModal = true;
    }

    handleAmend() {
        this.actionType = 'amend';
        this.responseNotes = '';
        this.showActionModal = true;
    }

    handleNotesChange(event) {
        this.responseNotes = event.target.value;
    }

    handleCancelAction() {
        this.showActionModal = false;
        this.actionType = '';
        this.responseNotes = '';
    }

    async handleConfirmAction() {
        const statusMap = {
            accept: 'Accepted',
            reject: 'Rejected',
            amend: 'Amended'
        };

        const newStatus = statusMap[this.actionType];
        if (!newStatus) return;

        if (this.actionType === 'reject' && !this.responseNotes.trim()) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Required',
                message: 'Please provide a reason for rejection.',
                variant: 'warning'
            }));
            return;
        }

        this.isProcessing = true;
        try {
            this.record = await updateNegotiationStatus({
                recordId: this.recordId,
                newStatus: newStatus,
                responseNotes: this.responseNotes
            });
            this.showActionModal = false;
            this.actionType = '';
            this.responseNotes = '';
            this.dispatchEvent(new ShowToastEvent({
                title: 'Success',
                message: `Status updated to ${newStatus}`,
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Error',
                message: error.body?.message || 'An error occurred',
                variant: 'error'
            }));
        } finally {
            this.isProcessing = false;
        }
    }

    handleNavigateToRfp() {
        if (this.record?.RFP__c) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: this.record.RFP__c,
                    actionName: 'view'
                }
            });
        }
    }

    clearPricingPopoverHoverTimer() {
        if (this._pricingPopoverHoverLeaveTimer) {
            window.clearTimeout(this._pricingPopoverHoverLeaveTimer);
            this._pricingPopoverHoverLeaveTimer = undefined;
        }
    }

    attachPricingPopoverGlobalListeners() {
        if (this._pricingPopoverGlobalsAttached) return;
        this._pricingPopoverGlobalsAttached = true;
        window.setTimeout(() => {
            window.addEventListener('click', this.handlePricingPopoverOutsideClick, true);
            window.addEventListener('keydown', this.handlePricingPopoverEscape);
        }, 0);
    }

    detachPricingPopoverGlobalListeners() {
        if (!this._pricingPopoverGlobalsAttached) return;
        this._pricingPopoverGlobalsAttached = false;
        window.removeEventListener('click', this.handlePricingPopoverOutsideClick, true);
        window.removeEventListener('keydown', this.handlePricingPopoverEscape);
    }

    closePricingPopover() {
        this.showRoomPricingPopover = false;
        this.clearPricingPopoverHoverTimer();
        this.detachPricingPopoverGlobalListeners();
    }

    openPricingPopover() {
        this.showRoomPricingPopover = true;
        this.attachPricingPopoverGlobalListeners();
    }

    handlePricingPopoverOutsideClick = (event) => {
        if (!this.showRoomPricingPopover) return;
        const host = this.template.querySelector('[data-rate-pricing-host]');
        if (!host) return;
        const path = event.composedPath();
        const inside = path.some((node) => node instanceof Node && host.contains(node));
        if (!inside) {
            this.closePricingPopover();
        }
    };

    handlePricingPopoverEscape = (event) => {
        if (event.key === 'Escape' && this.showRoomPricingPopover) {
            event.preventDefault();
            this.closePricingPopover();
        }
    };

    handlePricingInfoToggle(event) {
        event.stopPropagation();
        if (this.showRoomPricingPopover) {
            this.closePricingPopover();
        } else {
            this.clearPricingPopoverHoverTimer();
            this.openPricingPopover();
        }
    }

    handlePricingIconEnter() {
        this.clearPricingPopoverHoverTimer();
        this.openPricingPopover();
    }

    handlePricingIconLeave() {
        this.clearPricingPopoverHoverTimer();
        this._pricingPopoverHoverLeaveTimer = window.setTimeout(() => {
            this._pricingPopoverHoverLeaveTimer = undefined;
            this.closePricingPopover();
        }, 400);
    }

    handlePricingPopoverMouseEnter() {
        this.clearPricingPopoverHoverTimer();
    }

    handlePricingPopoverMouseLeave() {
        this.clearPricingPopoverHoverTimer();
        this._pricingPopoverHoverLeaveTimer = window.setTimeout(() => {
            this._pricingPopoverHoverLeaveTimer = undefined;
            this.closePricingPopover();
        }, 400);
    }
}