import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import loadAdminConsole from '@salesforce/apex/MembershipAdminController.loadAdminConsole';

const TIER_KEYS = ['Access', 'Select', 'Premier', 'Corporate'];

export default class MembershipAdminConsole extends NavigationMixin(LightningElement) {
    loading = true;
    payload;
    /** @type { unknown } */
    error;

    connectedCallback() {
        this.refreshCatalog();
    }

    async refreshCatalog() {
        this.loading = true;
        this.error = undefined;
        try {
            this.payload = await loadAdminConsole();
        } catch (e) {
            this.error = e;
            this.payload = undefined;
        } finally {
            this.loading = false;
        }
    }

    get pending() {
        return this.loading;
    }

    get hasData() {
        return !!this.payload;
    }

    /** Loaded OK but zero rows across catalog tables (permissions, stale cache before fix, or seed needed). */
    get showCatalogEmptyHint() {
        const p = this.payload;
        if (!p) return false;
        const b = p.benefits?.length ?? 0;
        const g = p.pricingGrid?.length ?? 0;
        const pr = p.promotions?.length ?? 0;
        return b === 0 && g === 0 && pr === 0;
    }

    get errorMessage() {
        const e = this.error;
        if (!e) return '';
        return e.body?.message || e.message || String(e);
    }

    get benefits() {
        return this.payload?.benefits || [];
    }

    get benefitMatrixRows() {
        const tiers = this.payload?.tiers || TIER_KEYS;
        const matrix = this.payload?.tierBenefitIncluded || {};
        const benefits = this.payload?.benefits || [];
        return benefits.map((b) => ({
            benefitId: b.id,
            name: b.name,
            category: b.category ? b.category.replace(/_/g, ' ') : '',
            summary: b.summary || '',
            cells: tiers.map((tier) => {
                const on = !!(matrix[tier] && matrix[tier][b.id]);
                return {
                    key: `${tier}-${b.id}`,
                    tier,
                    on,
                    markClass: on ? 'mac-mark mac-mark_on' : 'mac-mark mac-mark_off',
                    ariaInc: on ? 'Included in tier' : 'Not included'
                };
            })
        }));
    }

    get tierColumns() {
        return (this.payload?.tiers || TIER_KEYS).map((t) => ({ key: t, label: t }));
    }

    get pricingRows() {
        const rows = this.payload?.pricingGrid || [];
        const tiers = this.payload?.tiers || TIER_KEYS;
        return rows.map((row) => ({
            locationId: row.locationId,
            locationName: row.locationName,
            cells: tiers.map((tier) => ({
                key: `${row.locationId}-${tier}`,
                rateLabel: this.formatMoney(row.rateByTier ? row.rateByTier[tier] : null),
                scopeLabel: row.scopeByTier ? row.scopeByTier[tier] : ''
            }))
        }));
    }

    get promotions() {
        return (this.payload?.promotions || []).map((p) => ({
            ...p,
            discountLabel: this.formatDiscount(p.discountPercent),
            badgeText: p.active ? 'Active' : 'Inactive',
            badgeClass: p.active ? 'mac-badge mac-badge_on' : 'mac-badge mac-badge_off',
            roleLabel: p.agentRole ? p.agentRole.replace(/_/g, ' ') : '—'
        }));
    }

    formatMoney(v) {
        if (v === null || v === undefined || Number.isNaN(Number(v))) {
            return '—';
        }
        const n = Number(v);
        try {
            return new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD' }).format(n);
        } catch (e) {
            return `$${n.toFixed(2)}`;
        }
    }

    formatDiscount(raw) {
        if (raw === null || raw === undefined) {
            return '—';
        }
        let n = Number(raw);
        if (Number.isNaN(n)) {
            return '—';
        }
        if (n > 0 && n <= 1) {
            n *= 100;
        }
        return `${n.toFixed(0)}%`;
    }

    /** Quick-open standard new record forms for catalog administrators. */
    handleCreateCatalogItem(event) {
        const apiName = event.detail.value;
        if (!apiName) {
            return;
        }
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: {
                objectApiName: apiName,
                actionName: 'new'
            }
        });
    }
}
