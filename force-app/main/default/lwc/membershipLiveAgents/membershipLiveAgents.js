import { LightningElement, api, wire } from 'lwc';
import getLiveInsights from '@salesforce/apex/MembershipInsightService.getLiveInsights';

export default class MembershipLiveAgents extends LightningElement {
    @api recordId;
    wiredResult;
    insights = [];
    error;

    @wire(getLiveInsights, { membershipId: '$recordId' })
    wiredInsights(result) {
        this.wiredResult = result;
        if (result.data) {
            this.insights = result.data.map((row, i) => ({
                ...row,
                keyAttr: row.key || String(i),
                cardClass: this.cardClass(row.severity),
                roleSlug: this.roleSlug(row.agentRole)
            }));
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error;
            this.insights = [];
        }
    }

    roleSlug(role) {
        if (!role) return 'role-generic';
        return 'role-' + role.replace(/[^a-zA-Z0-9]/g, '_');
    }

    cardClass(sev) {
        const s = (sev || 'Info').toLowerCase();
        return 'mla-card mla-sev-' + s;
    }

    showDrawer = false;

    get previewInsights() {
        return (this.insights || []).slice(0, 3);
    }

    get hasInsights() {
        return this.insights && this.insights.length > 0;
    }

    get briefingDisabled() {
        return !this.insights || this.insights.length === 0 || this.error;
    }

    get summaryLine() {
        const n = this.insights ? this.insights.length : 0;
        const urgent = (this.insights || []).filter(
            i => i.severity === 'Critical' || i.severity === 'Warning'
        ).length;
        if (!n) return '';
        return urgent > 0
            ? `${urgent} priority signal${urgent > 1 ? 's' : ''} · ${n} briefing lines`
            : `${n} live briefing lines`;
    }

    handleOpenBriefing() {
        this.showDrawer = true;
    }

    handleCloseBriefing() {
        this.showDrawer = false;
    }
}
