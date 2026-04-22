import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRfpWithDetails from '@salesforce/apex/RFPAiClassificationService.getRfpWithDetails';
import getAiFillSuggestions from '@salesforce/apex/RFPAiClassificationService.getAiFillSuggestions';
import applyAiFillSelections from '@salesforce/apex/RFPAiClassificationService.applyAiFillSelections';
import distributeToHotels from '@salesforce/apex/RFPDistributionService.distributeToHotels';
import getLineItemsSummary from '@salesforce/apex/RFPDistributionService.getLineItemsSummary';

const RFP_STATUS_STEPS = ['New', 'AI Classification', 'Under Review', 'Distributed', 'In Negotiation', 'Finalized', 'Signed'];

export default class RfpRecordView extends NavigationMixin(LightningElement) {
    @api recordId;
    @api maxWidth = '100%';
    @api minHeight = 'auto';

    rfp;
    lineItems = [];
    error;
    isLoading = true;
    isDistributing = false;

    showAiFillPanel = false;
    isLoadingSuggestions = false;
    isApplyingSuggestions = false;
    suggestions = [];

    connectedCallback() {
        if (!this.recordId) {
            const match = window.location.pathname.match(/RFP__c\/([a-zA-Z0-9]{15,18})/);
            if (match) this.recordId = match[1];
        }
    }

    get containerStyle() {
        let s = this.maxWidth ? `max-width:${this.maxWidth};margin:0 auto;` : '';
        if (this.minHeight && this.minHeight !== 'auto') s += `min-height:${this.minHeight};`;
        return s;
    }

    @wire(getRfpWithDetails, { rfpId: '$recordId' })
    wiredRfp({ error, data }) {
        if (data) {
            this.rfp = data;
            this.error = undefined;
            this.isLoading = false;
        } else if (data === null) {
            this.rfp = undefined;
            this.isLoading = !this.recordId;
        } else if (error) {
            this.error = error;
            this.isLoading = false;
        }
    }

    @wire(getLineItemsSummary, { rfpId: '$recordId' })
    wiredItems({ error, data }) {
        if (data) {
            this.lineItems = data.map(item => ({
                ...item,
                statusClass: this.getItemStatusClass(item.Negotiation_Status__c),
                starDisplay: item.Star_Rating__c ? '\u2605'.repeat(Math.floor(item.Star_Rating__c)) : ''
            }));
        }
    }

    getItemStatusClass(status) {
        const map = {
            'New': 'item-status item-status_default',
            'Research Complete': 'item-status item-status_info',
            'Proposed': 'item-status item-status_info',
            'Sent to Hotel': 'item-status item-status_brand',
            'Under Hotel Review': 'item-status item-status_brand',
            'Accepted': 'item-status item-status_success',
            'Amended': 'item-status item-status_warning',
            'Rejected': 'item-status item-status_error',
            'Finalized': 'item-status item-status_success'
        };
        return map[status] || 'item-status item-status_default';
    }

    // Path
    get pathSteps() {
        const currentIdx = this.currentStatusIndex;
        return RFP_STATUS_STEPS.map((step, index) => {
            let cls = 'path-step';
            if (index < currentIdx) cls += ' path-step_complete';
            else if (index === currentIdx) cls += ' path-step_current';
            else cls += ' path-step_incomplete';
            return { label: step, class: cls, key: step };
        });
    }

    get currentStatusIndex() {
        if (!this.rfp) return 0;
        const idx = RFP_STATUS_STEPS.indexOf(this.rfp.Status__c);
        return idx >= 0 ? idx : 0;
    }

    // Getters
    get rfpName() { return this.rfp?.Name || ''; }
    get clientName() { return this.rfp?.Account__r?.Name || ''; }
    get market() { return this.rfp?.Market__c || ''; }
    get status() { return this.rfp?.Status__c || ''; }
    get cventId() { return this.rfp?.CVENT_RFP_ID__c || ''; }
    get priority() { return this.rfp?.Priority__c || ''; }
    get totalRoomNights() { return this.rfp?.Total_Room_Nights__c; }
    get estimatedRevenue() { return this.rfp?.Estimated_Revenue__c; }
    get totalHotels() { return this.rfp?.Total_Hotels__c; }
    get contractStart() { return this.rfp?.Contract_Start_Date__c; }
    get contractEnd() { return this.rfp?.Contract_End_Date__c; }
    get clientRequirements() { return this.rfp?.Client_Requirements__c || ''; }
    get travelPolicy() { return this.rfp?.Travel_Policy_Notes__c || ''; }
    get hasRequirements() { return !!this.rfp?.Client_Requirements__c; }
    get hasTravelPolicy() { return !!this.rfp?.Travel_Policy_Notes__c; }
    get hasLineItems() { return this.lineItems.length > 0; }
    get lineItemCount() { return this.lineItems.length; }

    get complexity() { return this.rfp?.RFP_Complexity__c || ''; }
    get clientTier() { return this.rfp?.Client_Tier__c || ''; }
    get volumeCategory() { return this.rfp?.Volume_Category__c || ''; }
    get riskLevel() { return this.rfp?.Risk_Level__c || ''; }
    get strategy() { return this.rfp?.Recommended_Strategy__c || ''; }
    get negotiator() { return this.rfp?.Assigned_Negotiator__c || ''; }
    get targetReduction() { return this.rfp?.Target_Rate_Reduction__c; }
    get responseDeadline() { return this.rfp?.Response_Deadline__c; }
    get internalNotes() { return this.rfp?.Internal_Notes__c || ''; }
    get hasClassificationData() {
        return this.complexity || this.clientTier || this.volumeCategory || this.riskLevel;
    }

    get priorityClass() {
        const p = this.priority;
        if (p === 'High') return 'priority-badge priority-badge_high';
        if (p === 'Low') return 'priority-badge priority-badge_low';
        return 'priority-badge priority-badge_medium';
    }

    get statusBadgeClass() {
        const s = this.status;
        if (s === 'Signed' || s === 'Finalized') return 'rfp-status-badge rfp-status_success';
        if (s === 'Distributed' || s === 'In Negotiation') return 'rfp-status-badge rfp-status_brand';
        return 'rfp-status-badge rfp-status_default';
    }

    get canRunAiFill() {
        const s = this.rfp?.Status__c;
        return s === 'New' || s === 'AI Classification' || s === 'Under Review';
    }

    get canDistribute() {
        const s = this.rfp?.Status__c;
        return s === 'AI Classification' || s === 'Under Review';
    }

    // AI Fill Panel
    get acceptedCount() {
        return this.suggestions.filter(s => s.accepted).length;
    }

    get totalSuggestionCount() {
        return this.suggestions.length;
    }

    get hasAcceptedSuggestions() {
        return this.acceptedCount > 0;
    }

    async handleOpenAiFill() {
        this.showAiFillPanel = true;
        this.isLoadingSuggestions = true;
        this.suggestions = [];

        try {
            const rawSuggestions = await getAiFillSuggestions({ rfpId: this.recordId });
            this.suggestions = rawSuggestions.map((s, idx) => ({
                ...s,
                key: s.fieldName + '_' + idx,
                accepted: true,
                hasCurrentValue: !!s.currentValue,
                isChanged: s.currentValue !== s.suggestedValue,
                confidenceClass: this.getConfidenceClass(s.confidence),
                confidenceLabel: s.confidence === 'High' ? 'High Confidence' : 'Medium Confidence'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Error Loading Suggestions',
                message: error.body?.message || 'Unable to generate AI suggestions.',
                variant: 'error'
            }));
            this.showAiFillPanel = false;
        } finally {
            this.isLoadingSuggestions = false;
        }
    }

    handleCloseAiFill() {
        this.showAiFillPanel = false;
        this.suggestions = [];
    }

    getConfidenceClass(confidence) {
        return confidence === 'High' ? 'confidence-badge confidence-badge_high' : 'confidence-badge confidence-badge_medium';
    }

    handleToggleSuggestion(event) {
        const fieldName = event.currentTarget.dataset.field;
        this.suggestions = this.suggestions.map(s => {
            if (s.fieldName === fieldName) {
                return { ...s, accepted: !s.accepted };
            }
            return s;
        });
    }

    handleAcceptAll() {
        this.suggestions = this.suggestions.map(s => ({ ...s, accepted: true }));
    }

    handleRejectAll() {
        this.suggestions = this.suggestions.map(s => ({ ...s, accepted: false }));
    }

    async handleApplySelections() {
        const accepted = this.suggestions.filter(s => s.accepted);
        if (accepted.length === 0) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'No Suggestions Selected',
                message: 'Please accept at least one suggestion before applying.',
                variant: 'warning'
            }));
            return;
        }

        this.isApplyingSuggestions = true;
        try {
            const selections = accepted.map(s => ({
                fieldName: s.fieldName,
                value: s.suggestedValue
            }));

            this.rfp = await applyAiFillSelections({
                rfpId: this.recordId,
                selectionsJson: JSON.stringify(selections)
            });

            const refreshedItems = await getLineItemsSummary({ rfpId: this.recordId });
            this.lineItems = refreshedItems.map(item => ({
                ...item,
                statusClass: this.getItemStatusClass(item.Negotiation_Status__c),
                starDisplay: item.Star_Rating__c ? '\u2605'.repeat(Math.floor(item.Star_Rating__c)) : ''
            }));

            this.showAiFillPanel = false;
            this.suggestions = [];

            this.dispatchEvent(new ShowToastEvent({
                title: 'AI Fill Applied',
                message: accepted.length + ' field(s) updated successfully.',
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Error Applying Suggestions',
                message: error.body?.message || 'An error occurred.',
                variant: 'error'
            }));
        } finally {
            this.isApplyingSuggestions = false;
        }
    }

    // Distribution
    async handleDistributeClick() {
        this.isDistributing = true;
        try {
            this.rfp = await distributeToHotels({ rfpId: this.recordId });
            const refreshedItems = await getLineItemsSummary({ rfpId: this.recordId });
            this.lineItems = refreshedItems.map(item => ({
                ...item,
                statusClass: this.getItemStatusClass(item.Negotiation_Status__c),
                starDisplay: item.Star_Rating__c ? '\u2605'.repeat(Math.floor(item.Star_Rating__c)) : ''
            }));
            this.dispatchEvent(new ShowToastEvent({
                title: 'Distribution Complete',
                message: 'RFP has been distributed to hotels.',
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Distribution Error',
                message: error.body?.message || 'An error occurred during distribution.',
                variant: 'error'
            }));
        } finally {
            this.isDistributing = false;
        }
    }

    handleNavigateToItem(event) {
        const itemId = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: itemId, actionName: 'view' }
        });
    }

    handleNavigateToAccount() {
        if (this.rfp?.Account__c) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: this.rfp.Account__c, actionName: 'view' }
            });
        }
    }
}