import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import loadAdminConsole from '@salesforce/apex/MembershipAdminController.loadAdminConsole';
import createMembershipTier from '@salesforce/apex/MembershipAdminController.createMembershipTier';

const TIER_KEYS = ['Access', 'Select', 'Premier', 'Corporate'];

export default class MembershipAdminConsole extends NavigationMixin(LightningElement) {
    loading = true;
    payload;
    /** @type { unknown } */
    error;

    newTierCode = '';
    newTierName = '';
    newTierSort = '';
    newTierDescription = '';
    tierCreateBusy = false;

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
        const defs = this.payload?.tierDefinitions;
        if (defs && defs.length > 0) {
            return defs.map((d) => ({
                key: d.tierCode,
                label: d.active === false ? `${d.name} (inactive)` : d.name
            }));
        }
        return (this.payload?.tiers || TIER_KEYS).map((t) => ({ key: t, label: t }));
    }

    get tierCardRows() {
        const defs = this.payload?.tierDefinitions || [];
        return defs.map((d, idx) => {
            const active = d.active !== false;
            const code = (d.tierCode || '').trim();
            const codeLabel = `TIER_${idx + 1}`;
            return {
                id: d.id,
                name: d.name || code || 'Tier',
                tierCode: code,
                active,
                codeLabel,
                cardClass: active
                    ? 'mac-card mac-card_tier mac-card_tier_on'
                    : 'mac-card mac-card_tier mac-card_tier_off',
                iconBgClass: active ? 'mac-tier-icon-bg mac-tier-icon-bg_on' : 'mac-tier-icon-bg mac-tier-icon-bg_off',
                summaryLine: this.describeTierCard(d)
            };
        });
    }

    describeTierCard(d) {
        if (d.description && d.description.trim().length > 0) {
            return d.description.trim();
        }
        const code = (d.tierCode || '').toLowerCase();
        const fallbacks = {
            access:    'Home club access and digital coaching. Entry point into the membership program.',
            select:    'Regional studio access, guest passes, and unlimited classes included.',
            premier:   'Full regional network with spa perks, coaching, and priority booking.',
            corporate: 'Employer-sponsored tier with full network access and HR utilization reporting.'
        };
        return fallbacks[code] || 'Add benefit links and club pricing rows to complete this tier.';
    }

    get hasTierDefinitions() {
        return (this.payload?.tierDefinitions || []).length > 0;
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

    handleNewTierCodeChange(event) {
        this.newTierCode = event.target.value || '';
    }

    handleNewTierNameChange(event) {
        this.newTierName = event.target.value || '';
    }

    handleNewTierSortChange(event) {
        this.newTierSort = event.target.value || '';
    }

    handleNewTierDescriptionChange(event) {
        this.newTierDescription = event.target.value || '';
    }

    get tierCreateDisabled() {
        return (
            this.tierCreateBusy ||
            !(this.newTierCode || '').trim() ||
            !(this.newTierName || '').trim()
        );
    }

    async handleCreateTier() {
        if (this.tierCreateDisabled) return;
        this.tierCreateBusy = true;
        try {
            let sortNum = null;
            if ((this.newTierSort || '').trim() !== '') {
                const n = Number(this.newTierSort);
                if (!Number.isNaN(n)) sortNum = n;
            }
            await createMembershipTier({
                tierCode: this.newTierCode.trim(),
                displayName: this.newTierName.trim(),
                sortOrder: sortNum,
                description: this.newTierDescription || ''
            });
            this.newTierCode = '';
            this.newTierName = '';
            this.newTierSort = '';
            this.newTierDescription = '';
            await this.refreshCatalog();
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Tier created',
                    message:
                        'New tier is available for memberships and catalog rows. Add benefit links and location pricing for this tier.',
                    variant: 'success'
                })
            );
        } catch (e) {
            const msg = e.body?.message || e.message || 'Could not create tier.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Tier not created',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.tierCreateBusy = false;
        }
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
