import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getRecentInvoices from '@salesforce/apex/MembershipInvoiceController.getRecentInvoices';
import getContractSnapshot from '@salesforce/apex/MembershipInvoiceController.getContractSnapshot';

export default class MembershipInvoiceRail extends NavigationMixin(LightningElement) {
    _recordId;

    loading = false;
    error;
    wiredRowsRaw = [];
    contractSnapshot;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value === this._recordId) {
            return;
        }
        this._recordId = value;
        if (value) {
            this.fetchPanelData();
        } else {
            this.wiredRowsRaw = [];
            this.contractSnapshot = undefined;
            this.loading = false;
            this.error = undefined;
        }
    }

    async fetchPanelData() {
        if (!this._recordId) {
            return;
        }
        this.loading = true;
        this.error = undefined;
        try {
            const [inv, snap] = await Promise.all([
                getRecentInvoices({ membershipId: this._recordId, rowLimit: 8 }),
                getContractSnapshot({ membershipId: this._recordId })
            ]);
            this.contractSnapshot = snap;
            this.wiredRowsRaw = (inv || []).map((row) => ({
                ...row,
                statusPillClass: this.statusClass(row.statusApi),
                connectorClass: row.statusApi === 'Past_Due' ? 'mir-line mir-line_warn' : 'mir-line mir-line_ok'
            }));
        } catch (e) {
            this.error = e;
            this.wiredRowsRaw = [];
            this.contractSnapshot = undefined;
        } finally {
            this.loading = false;
        }
    }

    get contract() {
        return this.contractSnapshot;
    }

    get tiles() {
        return this.wiredRowsRaw || [];
    }

    get emptyInvoices() {
        return !this.loading && !this.error && !!this.recordId && this.tiles.length === 0;
    }

    get countLabel() {
        const n = this.tiles.length;
        return n === 1 ? '1 invoice' : `${n} invoices`;
    }

    get showRail() {
        return !!this.recordId;
    }

    get errorDetail() {
        const e = this.error;
        if (!e) return '';
        return e.body?.message || e.message || '';
    }

    statusClass(api) {
        const k = (api || '').toLowerCase();
        if (k === 'paid') return 'mir-pill mir-pill_ok';
        if (k === 'open') return 'mir-pill mir-pill_open';
        if (k === 'past_due') return 'mir-pill mir-pill_warn';
        if (k === 'credited') return 'mir-pill mir-pill_soft';
        return 'mir-pill mir-pill_soft';
    }

    handleViewRelated() {
        if (!this.recordId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordRelationshipPage',
            attributes: {
                recordId: this.recordId,
                objectApiName: 'Membership__c',
                relationshipApiName: 'Invoices__r'
            }
        });
    }
}
