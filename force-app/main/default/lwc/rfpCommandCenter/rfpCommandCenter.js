import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getDashboardData from '@salesforce/apex/RFPCommandCenterController.getDashboardData';
import syncNewRfp from '@salesforce/apex/RFPIntakeService.syncNewRfp';

export default class RfpCommandCenter extends NavigationMixin(LightningElement) {
    @api maxWidth = '100%';
    @api minHeight = 'auto';
    dashData;
    error;
    isLoading = true;
    showIntakePanel = false;
    showAgentsPanel = false;
    showEngineModal = false;
    hoveredRfpId = null;
    tooltipTop = 0;
    tooltipRight = 0;
    syncingSource = null;
    syncedSource = null;
    wiredDashResult;

    @wire(getDashboardData)
    wiredDashboard(result) {
        this.wiredDashResult = result;
        if (result.data) {
            this.dashData = result.data;
            this.error = undefined;
            this.isLoading = false;
        } else if (result.error) {
            this.error = result.error;
            this.isLoading = false;
        }
    }

    get totalRfps() { return this.dashData?.totalRfps || 0; }
    get totalRevenue() { return this.dashData?.totalRevenue || 0; }
    get totalRoomNights() { return this.dashData?.totalRoomNights || 0; }
    get totalHotels() { return this.dashData?.totalHotels || 0; }

    get activeRfps() {
        if (!this.dashData?.statusBreakdown) return 0;
        return this.dashData.statusBreakdown
            .filter(s => !['Signed', 'Finalized'].includes(s.status))
            .reduce((sum, s) => sum + s.count, 0);
    }

    get statusBreakdown() {
        if (!this.dashData?.statusBreakdown) return [];
        const total = this.dashData.totalRfps || 1;
        const colorMap = {
            'New': '#9e9e9e',
            'AI Classification': '#1b2537',
            'Under Review': '#0176d3',
            'Distributed': '#5a3e9e',
            'In Negotiation': '#dd7a01',
            'Finalized': '#2e844a',
            'Signed': '#1a8a2e'
        };
        return this.dashData.statusBreakdown.map(s => ({
            ...s,
            pct: Math.round((s.count / total) * 100),
            barStyle: `width: ${Math.max((s.count / total) * 100, 0)}%; background: ${colorMap[s.status] || '#ccc'};`,
            dotStyle: `background: ${colorMap[s.status] || '#ccc'};`
        }));
    }

    get topClients() {
        if (!this.dashData?.topClients) return [];
        const maxRev = this.dashData.topClients.length > 0
            ? this.dashData.topClients[0].totalRevenue
            : 1;
        return this.dashData.topClients.map(c => ({
            ...c,
            barStyle: `width: ${Math.max((c.totalRevenue / maxRev) * 100, 8)}%;`
        }));
    }

    get hasTopClients() {
        return this.topClients.length > 0;
    }

    get rfps() {
        if (!this.dashData?.rfps) return [];
        return this.dashData.rfps.map(r => {
            const pct = r.progressPercent || 0;
            const progressColor = pct >= 80 ? '#2e844a' : pct >= 40 ? '#dd7a01' : '#9e9e9e';
            return {
                ...r,
                statusClass: this.getStatusClass(r.status),
                priorityClass: this.getPriorityClass(r.priority),
                progressStyle: `width: ${pct}%; background: ${progressColor};`,
                progressTextClass: pct >= 80 ? 'progress-pct progress-pct_high' : pct >= 40 ? 'progress-pct progress-pct_mid' : 'progress-pct progress-pct_low',
                recommendedAction: this.getRecommendedAction(r)
            };
        });
    }

    get hoveredRfp() {
        if (!this.hoveredRfpId || !this.dashData?.rfps) return null;
        const r = this.dashData.rfps.find(x => x.id === this.hoveredRfpId);
        if (!r) return null;
        return { ...r, recommendedAction: this.getRecommendedAction(r) };
    }

    get tooltipStyle() {
        return `top: ${this.tooltipTop}px; right: ${this.tooltipRight}px;`;
    }

    get hasRfps() { return this.rfps.length > 0; }

    get upcomingRenewals() {
        if (!this.dashData?.upcomingRenewals) return [];
        return this.dashData.upcomingRenewals.map(r => {
            const endDate = new Date(r.contractEnd);
            const today = new Date();
            const daysLeft = Math.ceil((endDate - today) / (1000 * 60 * 60 * 24));
            return {
                ...r,
                daysLeft,
                urgencyClass: daysLeft <= 30 ? 'urgency urgency_critical' : (daysLeft <= 60 ? 'urgency urgency_warning' : 'urgency urgency_ok'),
                urgencyLabel: daysLeft <= 0 ? 'Expired' : daysLeft + ' days'
            };
        });
    }

    get hasRenewals() { return this.upcomingRenewals.length > 0; }

    getStatusClass(status) {
        const map = {
            'New': 'status-pill status-pill_default',
            'AI Classification': 'status-pill status-pill_dark',
            'Under Review': 'status-pill status-pill_info',
            'Distributed': 'status-pill status-pill_purple',
            'In Negotiation': 'status-pill status-pill_warning',
            'Finalized': 'status-pill status-pill_success',
            'Signed': 'status-pill status-pill_success'
        };
        return map[status] || 'status-pill status-pill_default';
    }

    getPriorityClass(priority) {
        if (priority === 'High') return 'priority-dot priority-dot_high';
        if (priority === 'Low') return 'priority-dot priority-dot_low';
        return 'priority-dot priority-dot_medium';
    }

    getRecommendedAction(rfp) {
        const pct = rfp.progressPercent || 0;
        if (rfp.status === 'Finalized' || rfp.status === 'Signed') return 'RFP complete. No action required.';
        if (rfp.status === 'New') return 'Run AI classification and distribute to hotels.';
        if (pct === 0) return 'No hotel responses yet. Follow up with properties.';
        if (rfp.rejectedItems > 0 && rfp.acceptedItems === 0) return 'All responses are rejections. Initiate re-negotiation.';
        if (rfp.rejectedItems > 0) return `${rfp.rejectedItems} rejection(s) — review counter-proposals and re-engage.`;
        if (rfp.amendedItems > 0) return `${rfp.amendedItems} amendment(s) pending review. Evaluate counter-terms.`;
        if (pct >= 80) return 'Near completion. Review remaining pending hotels.';
        if (pct >= 40) return 'Progressing well. Monitor outstanding responses.';
        return 'Early stage — allow time for hotel responses.';
    }

    handleProgressHover(event) {
        event.stopPropagation();
        const rfpId = event.currentTarget.dataset.rfpid;
        const rect = event.currentTarget.getBoundingClientRect();
        this.tooltipTop = rect.top - 8;
        this.tooltipRight = window.innerWidth - rect.right;
        this.hoveredRfpId = rfpId;
    }

    handleProgressLeave() {
        this.hoveredRfpId = null;
    }

    handleNavigateToRfp(event) {
        const rfpId = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: rfpId, actionName: 'view' }
        });
    }

    handleNavigateToClient(event) {
        event.stopPropagation();
        const clientId = event.currentTarget.dataset.id;
        if (clientId) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: clientId, actionName: 'view' }
            });
        }
    }

    handleNavigateToRfpList() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'RFP__c', actionName: 'list' },
            state: { filterName: 'Recent' }
        });
    }

    get integrations() {
        const base = [
            { key: 'cvent', name: 'Cvent Transient', description: 'Automated RFP ingestion from Cvent Transient marketplace', status: 'Connected', statusClass: 'int-status int-status_active', icon: 'utility:connected_apps', iconBg: 'int-icon-bg int-icon-bg_blue', lastSync: '2 min ago' },
            { key: 'hrs', name: 'HRS', description: 'Hotel reservation & RFP data feed from HRS Global', status: 'Connected', statusClass: 'int-status int-status_active', icon: 'utility:world', iconBg: 'int-icon-bg int-icon-bg_green', lastSync: '15 min ago' },
            { key: 'sabre', name: 'Sabre Hotel RFP', description: 'GDS-linked corporate rate proposals via Sabre', status: 'Connected', statusClass: 'int-status int-status_active', icon: 'utility:travel_and_places', iconBg: 'int-icon-bg int-icon-bg_purple', lastSync: '8 min ago' },
            { key: 'nexus', name: 'Nexus IT', description: 'Internal property management system sync', status: 'Connected', statusClass: 'int-status int-status_active', icon: 'utility:setup', iconBg: 'int-icon-bg int-icon-bg_teal', lastSync: '1 min ago' }
        ];
        return base.map(i => ({
            ...i,
            cardClass: this.syncingSource === i.name ? 'mini-card mini-card_syncing' :
                        this.syncedSource === i.name ? 'mini-card mini-card_synced' : 'mini-card',
            isSyncing: this.syncingSource === i.name,
            isSynced: this.syncedSource === i.name
        }));
    }

    get agents() {
        return [
            { key: 'intake', name: 'Intake Agent', description: 'Parses inbound RFPs, extracts structured data, and creates Salesforce records', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:download', iconBg: 'int-icon-bg int-icon-bg_blue', pulse: true },
            { key: 'processing', name: 'Processing Agent', description: 'Validates data completeness, enriches hotel details, and triggers classification', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:process', iconBg: 'int-icon-bg int-icon-bg_green', pulse: true },
            { key: 'research', name: 'Hotel Market Research Agent', description: 'Deep-dives into market rates, RevPAR trends, and competitive positioning per property', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:magicwand', iconBg: 'int-icon-bg int-icon-bg_purple', pulse: true },
            { key: 'negotiation', name: 'Negotiation Agent', description: 'Generates counter-offers, analyzes rate elasticity, and recommends negotiation strategy', status: 'Offline', statusClass: 'agent-status agent-status_offline', icon: 'utility:comments', iconBg: 'int-icon-bg int-icon-bg_gray', pulse: false },
            { key: 'liaison', name: 'Hotel Liaison Agent', description: 'Manages outbound communications with hotel contacts and tracks response timelines', status: 'Offline', statusClass: 'agent-status agent-status_offline', icon: 'utility:email', iconBg: 'int-icon-bg int-icon-bg_gray', pulse: false }
        ];
    }

    get activeAgentCount() {
        return this.agents.filter(a => a.status === 'Active').length;
    }

    get totalAgentCount() {
        return this.agents.length;
    }

    get activeIntegrationCount() {
        return this.integrations.filter(i => i.status === 'Connected').length;
    }

    async handleIntegrationSync(event) {
        event.stopPropagation();
        const source = event.currentTarget.dataset.source;
        if (this.syncingSource) return;

        this.syncingSource = source;
        try {
            const result = await syncNewRfp({ source });
            this.syncingSource = null;
            this.syncedSource = source;

            this.dispatchEvent(new ShowToastEvent({
                title: 'New RFP Synced!',
                message: `${result.rfpName} created for ${result.market} — ${result.clientName} (${result.hotelCount} hotels)`,
                variant: 'success'
            }));

            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => { this.syncedSource = null; }, 3000);

            await refreshApex(this.wiredDashResult);
        } catch (error) {
            this.syncingSource = null;
            this.dispatchEvent(new ShowToastEvent({
                title: 'Sync Failed',
                message: error.body?.message || 'Unable to sync new RFP. All markets may already be assigned.',
                variant: 'error'
            }));
        }
    }

    handleOpenIntakePanel() { this.showIntakePanel = true; }
    handleCloseIntakePanel() { this.showIntakePanel = false; }

    handleOpenAgentsPanel() { this.showAgentsPanel = true; }
    handleCloseAgentsPanel() { this.showAgentsPanel = false; }

    get containerStyle() {
        let s = this.maxWidth ? `max-width:${this.maxWidth};margin:0 auto;` : '';
        if (this.minHeight && this.minHeight !== 'auto') s += `min-height:${this.minHeight};`;
        return s;
    }

    handleOpenEngineModal() { this.showEngineModal = true; }
    handleCloseEngineModal() { this.showEngineModal = false; }
}