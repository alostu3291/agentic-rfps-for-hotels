import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getDashboardData from '@salesforce/apex/MembershipCommandCenterController.getDashboardData';
import getLocationFilterOptions from '@salesforce/apex/MembershipCommandCenterController.getLocationFilterOptions';
import seedDemoWorkspace from '@salesforce/apex/MembershipDemoService.seedDemoWorkspace';
import purgeDemoWorkspace from '@salesforce/apex/MembershipDemoService.purgeDemoWorkspace';
import simulateAgentPulse from '@salesforce/apex/MembershipDemoService.simulateAgentPulse';

export default class MembershipCommandCenter extends NavigationMixin(LightningElement) {
    dashData;
    error;
    isLoading = true;
    showAgentsPanel = false;
    showDataSourcesPanel = false;
    showEngineModal = false;
    wiredDashResult;
    wiredLocationFilterResult;
    seeding = false;
    purging = false;
    pulsing = false;
    selectedLocationId = '';
    locationOptions = [];

    @wire(getLocationFilterOptions)
    wiredLocationOptions(result) {
        this.wiredLocationFilterResult = result;
        if (result.data) {
            this.locationOptions = result.data;
        }
    }

    @wire(getDashboardData, { locationIdFilter: '$selectedLocationId' })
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

    handleLocationChange(event) {
        this.selectedLocationId = event.detail.value || '';
        this.isLoading = true;
    }

    get locationScopeLabel() {
        return this.dashData?.activeLocationFilterLabel || '';
    }

    get seedingOrPurging() {
        return this.seeding || this.purging;
    }

    get showLocationScopeChip() {
        return !!this.selectedLocationId && !!this.locationScopeLabel;
    }

    get totalMembers() { return this.dashData?.totalMembers ?? 0; }
    get activeMembers() { return this.dashData?.activeMembers ?? 0; }
    get avgEngagement() { return this.dashData?.avgEngagement ?? 0; }
    get atRiskCount() { return this.dashData?.atRiskCount ?? 0; }
    get frozenCount() { return this.dashData?.frozenCount ?? 0; }

    get statusBreakdown() {
        if (!this.dashData?.statusBreakdown) return [];
        const total = this.dashData.totalMembers || 1;
        const colorMap = {
            'Prospect': '#94a3b8',
            'Trial': '#38bdf8',
            'Active': '#10b981',
            'At Risk': '#f59e0b',
            'Frozen': '#6366f1',
            'Past Due': '#ef4444',
            'Cancelled': '#64748b',
            'Lapsed': '#475569'
        };
        return this.dashData.statusBreakdown.map(s => ({
            ...s,
            barStyle: `width:${Math.max((s.count / total) * 100, 0)}%;background:${colorMap[s.status] || '#94a3b8'};`,
            dotStyle: `background:${colorMap[s.status] || '#94a3b8'};`
        }));
    }

    get memberships() { return this.dashData?.memberships || []; }
    get hasMemberships() { return this.memberships.length > 0; }

    get agents() {
        return [
            { key: 'intake', name: 'Member Intake Agent', description: 'Unifies web trials, POS sign-ups, and promo codes into a single member profile.', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:user', iconBg: 'int-icon-bg int-icon-bg_blue', pulse: true },
            { key: 'engage', name: 'Engagement Agent', description: 'Correlates visits, classes, and goals — raises health score and surfaces streaks.', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:trending', iconBg: 'int-icon-bg int-icon-bg_teal', pulse: true },
            { key: 'policy', name: 'Policy & Billing Agent', description: 'Enforces freeze windows, tenure rules, and billing pause choreography.', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:lock', iconBg: 'int-icon-bg int-icon-bg_purple', pulse: true },
            { key: 'collections', name: 'Collections Agent', description: 'Monitors AR / dues, revokes access on delinquency, triggers dunning email and ACS sync.', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:money', iconBg: 'int-icon-bg int-icon-bg_orange', pulse: true },
            { key: 'retention', name: 'Retention Agent', description: 'Detects dormancy, schedules win-back journeys, escalates at-risk accounts.', status: 'Active', statusClass: 'agent-status agent-status_active', icon: 'utility:reminder', iconBg: 'int-icon-bg int-icon-bg_green', pulse: true },
            { key: 'growth', name: 'Growth Agent', description: 'Employer promo routing, referral loops, and upsell triggers (B2B ready).', status: 'Offline', statusClass: 'agent-status agent-status_offline', icon: 'utility:metrics', iconBg: 'int-icon-bg int-icon-bg_gray', pulse: false }
        ];
    }

    get activeAgentCount() {
        return this.agents.filter((a) => a.status === 'Active').length;
    }

    get totalAgentCount() {
        return this.agents.length;
    }

    get dataSources() {
        return [
            {
                key: 'locations',
                name: 'Club locations',
                description: 'Salesforce Location records for each club, studio, or venue — drives Command Center filters and home-location on memberships.',
                status: 'Connected',
                statusClass: 'int-status int-status_active',
                icon: 'utility:location',
                iconBg: 'int-icon-bg int-icon-bg_blue',
                meta: 'Last sync: live · POS & access control feeds'
            },
            {
                key: 'website',
                name: 'Club website',
                description: 'Trials, class bookings, and member profile updates from your branded web experience — written as Participation Events.',
                status: 'Connected',
                statusClass: 'int-status int-status_active',
                icon: 'utility:link',
                iconBg: 'int-icon-bg int-icon-bg_green',
                meta: 'Last sync: ~3 min ago · Webhooks'
            },
            {
                key: 'partners',
                name: 'Partner websites',
                description: 'Employer wellness portals, referral partners, and promo landing pages — routes B2B and campaign enrollments into Membership.',
                status: 'Connected',
                statusClass: 'int-status int-status_active',
                icon: 'utility:world',
                iconBg: 'int-icon-bg int-icon-bg_purple',
                meta: 'Last sync: ~12 min ago · Partner API'
            }
        ];
    }

    get activeDataSourceCount() {
        return this.dataSources.length;
    }

    handleOpenDataSourcesPanel() {
        this.showDataSourcesPanel = true;
    }

    handleCloseDataSourcesPanel() {
        this.showDataSourcesPanel = false;
    }

    handleDemoToolsSelect(event) {
        const value = event.detail.value;
        if (value === 'seed') {
            this.handleSeedDemo();
        } else if (value === 'clear') {
            this.handlePurgeDemo();
        }
    }

    handleNavigateToMembership(event) {
        const id = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, actionName: 'view' }
        });
    }

    handleNavigateToList() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'Membership__c', actionName: 'list' },
            state: { filterName: 'All_Memberships' }
        });
    }

    handleOpenAgentsPanel() { this.showAgentsPanel = true; }
    handleCloseAgentsPanel() { this.showAgentsPanel = false; }
    handleOpenEngineModal() { this.showEngineModal = true; }
    handleCloseEngineModal() { this.showEngineModal = false; }

    async handlePurgeDemo() {
        const ok = window.confirm(
            'Delete ALL hub demo data?\n\nThis removes participation events, agent logs, memberships, and locations.\nContacts are not deleted.'
        );
        if (!ok) return;
        this.purging = true;
        try {
            const r = await purgeDemoWorkspace();
            const msg = [
                `${r.membershipsDeleted ?? 0} memberships`,
                `${r.locationsDeleted ?? 0} locations`,
                `${r.participationEventsDeleted ?? 0} visits`,
                `${r.agentLogsDeleted ?? 0} logs`
            ].join(' · ');
            this.dispatchEvent(new ShowToastEvent({
                title: 'Membership Hub data cleared',
                message: msg,
                variant: 'success'
            }));
            await refreshApex(this.wiredDashResult);
            if (this.wiredLocationFilterResult) {
                await refreshApex(this.wiredLocationFilterResult);
            }
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Clear failed',
                message: e.body?.message || e.message,
                variant: 'error'
            }));
        } finally {
            this.purging = false;
        }
    }

    async handleSeedDemo() {
        this.seeding = true;
        try {
            const result = await seedDemoWorkspace();
            const locPart = result.locationsCreated != null ? `, ${result.locationsCreated} locations` : '';
            const contactPart =
                result.contactsUpdated != null ? `updated ${result.contactsUpdated} contact portraits` : 'used latest contacts';
            this.dispatchEvent(new ShowToastEvent({
                title: 'Demo workspace ready',
                message: `${contactPart}${locPart}, ${result.membershipsCreated} memberships — catalog & promos seeded.`,
                variant: 'success'
            }));
            await refreshApex(this.wiredDashResult);
            if (this.wiredLocationFilterResult) {
                await refreshApex(this.wiredLocationFilterResult);
            }
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Seed failed',
                message: e.body?.message || e.message,
                variant: 'error'
            }));
        } finally {
            this.seeding = false;
        }
    }

    async handleSimulatePulse() {
        this.pulsing = true;
        try {
            await simulateAgentPulse();
            this.dispatchEvent(new ShowToastEvent({
                title: 'Agent pulse sent',
                message: 'Background agents logged a simulated sweep on a membership.',
                variant: 'success'
            }));
            await refreshApex(this.wiredDashResult);
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Pulse failed',
                message: e.body?.message || e.message,
                variant: 'error'
            }));
        } finally {
            this.pulsing = false;
        }
    }
}
