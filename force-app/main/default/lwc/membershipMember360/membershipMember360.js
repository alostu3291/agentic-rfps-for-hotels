import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getMember360 from '@salesforce/apex/MembershipRecordController.getMember360';
import getPendingFreezeTasksForMembership from '@salesforce/apex/MembershipAutomationService.getPendingFreezeTasksForMembership';
import simulateFreezeApprovalRequest from '@salesforce/apex/MembershipAutomationService.simulateFreezeApprovalRequest';
import simulateDelinquentDues from '@salesforce/apex/MembershipAutomationService.simulateDelinquentDues';
import resetMembershipSimulations from '@salesforce/apex/MembershipAutomationService.resetMembershipSimulations';
import approveFreezeFromTask from '@salesforce/apex/MembershipAutomationService.approveFreezeFromTask';
import rejectFreezeFromTask from '@salesforce/apex/MembershipAutomationService.rejectFreezeFromTask';
import getMembershipCollectionsBundle from '@salesforce/apex/MembershipCollectionsController.getMembershipCollectionsBundle';
import simulateCollectionsQueue from '@salesforce/apex/MembershipCollectionsController.simulateCollectionsQueue';
import recordCollectionsStaffAction from '@salesforce/apex/MembershipCollectionsController.recordCollectionsStaffAction';

const ELIGIBLE_SIM_STATUS = new Set(['Active', 'Trial', 'At_Risk']);

export default class MembershipMember360 extends LightningElement {
    @api recordId;
    wiredMember360Result;
    payload;
    error;

    _escapeHandler;

    connectedCallback() {
        this._escapeHandler = (e) => {
            if (e.key === 'Escape' && this.simPanelOpen) {
                this.handleCloseSimPanel();
            }
        };
        window.addEventListener('keydown', this._escapeHandler);
    }

    disconnectedCallback() {
        window.removeEventListener('keydown', this._escapeHandler);
    }

    freezeDays = 30;
    freezeReason = '';
    freezeBusy = false;

    collectionsBusy = false;

    collQueueBusy = false;

    collActionBusy = false;

    selectedCollAction = '';

    resetBusy = false;

    freezeTaskBusyId;

    /** Demo simulations panel (gear menu) */
    simPanelOpen = false;

    wiredFreezeTasksResult;

    wiredCollBundleResult;

    @wire(getMembershipCollectionsBundle, { membershipId: '$recordId' })
    wiredCollBundle(result) {
        this.wiredCollBundleResult = result;
    }

    @wire(getPendingFreezeTasksForMembership, { membershipId: '$recordId' })
    wiredFreezeTasks(result) {
        this.wiredFreezeTasksResult = result;
    }

    @wire(getMember360, { membershipId: '$recordId' })
    wiredMember360(result) {
        this.wiredMember360Result = result;
        if (result.data) {
            this.payload = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error;
            this.payload = undefined;
        }
    }

    get pending() {
        return !!this.recordId && !this.payload && !this.error;
    }

    get profile() {
        return this.payload?.profile;
    }

    get pendingFreezeTasks() {
        return this.wiredFreezeTasksResult?.data || [];
    }

    get hasPendingFreezeTasks() {
        return this.pendingFreezeTasks.length > 0;
    }

    get collectionsUiEligible() {
        const p = this.profile;
        if (!p) return false;
        const s = p.statusApi;
        if (s === 'At_Risk' || s === 'On_Hold' || s === 'Past_Due') return true;
        if (p.riskLevel === 'High' || p.riskLevel === 'Medium') return true;
        if (p.duesCurrent === false) return true;
        return false;
    }

    get showCollectionsSection() {
        return !!this.recordId && this.collectionsUiEligible;
    }

    get collBundle() {
        return this.wiredCollBundleResult?.data;
    }

    get collExposureDisplay() {
        return this.collBundle?.exposureLabel || this.profile?.collectionsExposureLabel || '—';
    }

    get collOpenTaskCards() {
        const rows = this.collBundle?.openTasks || [];
        return rows.map((row) => ({
            ...row,
            dueLabel: row.activityDate
                ? new Date(row.activityDate + 'T12:00:00').toLocaleDateString(undefined, {
                      month: 'short',
                      day: 'numeric',
                      year: 'numeric'
                  })
                : '—'
        }));
    }

    get hasCollOpenTasks() {
        return this.collOpenTaskCards.length > 0;
    }

    get collCompletedTasks() {
        return this.collBundle?.completedTasks || [];
    }

    get hasCollCompletedTasks() {
        return this.collCompletedTasks.length > 0;
    }

    get collAgentTrail() {
        return this.collBundle?.agentTrail || [];
    }

    get hasCollAgentTrail() {
        return this.collAgentTrail.length > 0;
    }

    get collActionOptionsForCombo() {
        const opts = this.collBundle?.actionOptions || [];
        return opts.map((o) => ({ label: o.label, value: o.apiValue }));
    }

    get collSimQueueDisabled() {
        if (!this.collectionsUiEligible || !this.recordId) return true;
        return this.collQueueBusy || this.freezeBusy || this.collectionsBusy || this.resetBusy;
    }

    get collQueueSimHint() {
        if (this.collectionsUiEligible) return '';
        return 'Seeds when status is At Risk, On Hold, or Past Due; risk is Medium/High; or dues are not current.';
    }

    get collLogActionDisabled() {
        return (
            !this.recordId ||
            !this.selectedCollAction ||
            this.collActionBusy ||
            this.freezeBusy ||
            this.collectionsBusy ||
            this.resetBusy ||
            this.collQueueBusy
        );
    }

    get freezeTaskCards() {
        const busyId = this.freezeTaskBusyId;
        return this.pendingFreezeTasks.map((row) => ({
            ...row,
            daysLabel: row.freezeDays != null ? `${row.freezeDays} days` : '—',
            dueLabel: row.activityDate
                ? new Date(row.activityDate + 'T12:00:00').toLocaleDateString(undefined, {
                      month: 'short',
                      day: 'numeric',
                      year: 'numeric'
                  })
                : '—',
            actionBusy: busyId === row.taskId
        }));
    }

    get hasMemberPhoto() {
        const u = this.profile?.photoUrl;
        return !!(u != null && String(u).trim() !== '');
    }

    get stats() {
        return (
            this.payload?.stats || {
                activityCount30d: 0,
                totalParticipationEvents: 0,
                lastActivityLabel: '—'
            }
        );
    }

    get activities() {
        return this.payload?.activities || [];
    }

    get hasActivities() {
        return this.activities.length > 0;
    }

    get agentSignals() {
        const raw = this.payload?.agentSignals || [];
        return raw.map((sig) => ({
            ...sig,
            severityPillClass: this.signalPillClass(sig.severity)
        }));
    }

    get hasSignals() {
        return this.agentSignals.length > 0;
    }

    signalPillClass(sev) {
        const s = (sev || '').toLowerCase();
        let key = 'info';
        if (s === 'warning') key = 'warn';
        else if (s === 'critical' || s === 'error') key = 'critical';
        else if (s === 'success') key = 'success';
        return `m360-sev-pill m360-sev-pill_${key}`;
    }

    get agentLogs() {
        const logs = this.payload?.agentLogs || [];
        return logs.map((row) => ({
            ...row,
            timeFormatted: row.CreatedDate ? new Date(row.CreatedDate).toLocaleString() : '',
            logSevClass: this.severityClass(row.Severity__c),
            showSim: row.Is_Simulated__c === true
        }));
    }

    get hasLogs() {
        return this.agentLogs.length > 0;
    }

    severityClass(sev) {
        const s = (sev || '').toLowerCase();
        if (s === 'critical' || s === 'error') return 'm360-mini-sev m360-mini-sev_critical';
        if (s === 'warning') return 'm360-mini-sev m360-mini-sev_warning';
        if (s === 'success') return 'm360-mini-sev m360-mini-sev_success';
        return 'm360-mini-sev m360-mini-sev_info';
    }

    get engagementPct() {
        const p = this.profile;
        if (!p || p.engagementScore == null) return 0;
        return Math.min(100, Math.max(0, p.engagementScore));
    }

    get engagementStyle() {
        const pct = this.engagementPct;
        const color = pct >= 75 ? '#2e844a' : pct >= 45 ? '#dd7a01' : '#64748b';
        return `width:${pct}%;background:${color};`;
    }

    get initials() {
        const n = this.profile?.contactName || '';
        const parts = n.trim().split(/\s+/).filter(Boolean);
        if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
        if (parts.length === 1 && parts[0].length >= 2) return parts[0].substring(0, 2).toUpperCase();
        return 'MB';
    }

    get freezeSimDisabled() {
        if (
            !this.profile?.statusApi ||
            this.freezeBusy ||
            this.collectionsBusy ||
            this.resetBusy ||
            this.collQueueBusy ||
            this.collActionBusy
        )
            return true;
        return !ELIGIBLE_SIM_STATUS.has(this.profile.statusApi);
    }

    get freezeDisabledHint() {
        if (!this.profile?.statusApi) return '';
        if (ELIGIBLE_SIM_STATUS.has(this.profile.statusApi)) return '';
        return 'Simulated freeze requests only apply when status is Active, Trial, or At Risk.';
    }

    get showAccessHoldBanner() {
        const p = this.profile;
        if (!p) return false;
        if (p.statusApi === 'On_Hold') return true;
        return p.duesCurrent === false;
    }

    get collectionsSimDisabled() {
        if (
            !this.profile?.statusApi ||
            this.collectionsBusy ||
            this.freezeBusy ||
            this.resetBusy ||
            this.collQueueBusy ||
            this.collActionBusy
        )
            return true;
        return !ELIGIBLE_SIM_STATUS.has(this.profile.statusApi);
    }

    get resetSimDisabled() {
        return (
            !this.recordId ||
            this.resetBusy ||
            this.freezeBusy ||
            this.collectionsBusy ||
            this.collQueueBusy ||
            this.collActionBusy
        );
    }

    get collectionsDisabledHint() {
        if (!this.profile?.statusApi) return '';
        if (ELIGIBLE_SIM_STATUS.has(this.profile.statusApi)) return '';
        return 'Delinquency simulation runs only when status is Active, Trial, or At Risk.';
    }

    get gearButtonClass() {
        return this.simPanelOpen ? 'm360-gear-wrap m360-gear-wrap_active' : 'm360-gear-wrap';
    }

    handleOpenSimPanel() {
        this.simPanelOpen = true;
    }

    handleCloseSimPanel() {
        this.simPanelOpen = false;
    }

    handleFreezeDaysChange(event) {
        const v = parseInt(event.target.value, 10);
        if (!Number.isNaN(v)) this.freezeDays = v;
    }

    handleFreezeReasonChange(event) {
        this.freezeReason = event.target.value;
    }

    async handleSimulateFreeze() {
        if (this.freezeSimDisabled || !this.recordId) return;
        const days = Number(this.freezeDays);
        if (Number.isNaN(days) || days < 14 || days > 90) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Invalid duration',
                    message: 'Choose a freeze length between 14 and 90 days.',
                    variant: 'error'
                })
            );
            return;
        }

        this.freezeBusy = true;
        try {
            const out = await simulateFreezeApprovalRequest({
                membershipId: this.recordId,
                freezeDays: days,
                reason: this.freezeReason || ''
            });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredFreezeTasksResult) {
                await refreshApex(this.wiredFreezeTasksResult);
            }
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }

            const taskCreated = out.taskCreated === true;
            const name = out.approverName || 'Approver';
            const rule = out.routingRule || '';

            this.dispatchEvent(
                new ShowToastEvent({
                    title: taskCreated ? 'Approval routed' : 'Routed with task warning',
                    message: taskCreated
                        ? `Task assigned to ${name}. ${rule}`
                        : `Intent logged; task could not be assigned to ${name}. Check agent log for details.`,
                    variant: taskCreated ? 'success' : 'warning',
                    mode: 'sticky'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message
                    ? e.body.message
                    : e.message || 'Could not submit simulated freeze request.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Cannot submit freeze request',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.freezeBusy = false;
        }
    }

    async handleSimulateDelinquent() {
        if (this.collectionsSimDisabled || !this.recordId) return;

        this.collectionsBusy = true;
        try {
            const delinqOut = await simulateDelinquentDues({ membershipId: this.recordId });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }

            const exp = delinqOut?.collectionsExposure;
            const expNote =
                exp != null
                    ? ` At-risk revenue (exposure) set to $${Number(exp).toFixed(2)} on this membership.`
                    : '';

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Collections simulation complete',
                    message:
                        'Status set to On Hold; dues flagged not current; simulated collections email logged. Physical access revoked until payment.' +
                        expNote,
                    variant: 'warning',
                    mode: 'sticky'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message
                    ? e.body.message
                    : e.message || 'Could not run delinquency simulation.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Simulation blocked',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.collectionsBusy = false;
        }
    }

    async handleResetSimulations() {
        if (this.resetSimDisabled || !this.recordId) return;

        // Close the gear popout first so nothing blocks the confirmation UI.
        this.simPanelOpen = false;
        await new Promise((resolve) => setTimeout(resolve, 0));

        // Use native confirm: lightning/confirm LightningConfirm is undefined in some orgs/runtime builds (throws on .open).
        const confirmed = window.confirm(
            'Reset all simulations?\n\n' +
                'This restores Active status, clears dues and freeze simulation fields, deletes simulated agent log rows for this membership, removes collections-queue (MEM-COLL) tasks, and removes freeze approval tasks when your user can delete them.'
        );

        if (!confirmed) return;

        this.resetBusy = true;
        try {
            const out = await resetMembershipSimulations({ membershipId: this.recordId });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredFreezeTasksResult) {
                await refreshApex(this.wiredFreezeTasksResult);
            }
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }

            const logs = out.simulatedLogsRemoved ?? 0;
            const tasks = out.freezeTasksRemoved ?? 0;
            const taskAttempt = out.freezeTasksAttempted ?? 0;
            const collTasks = out.collectionsTasksRemoved ?? 0;

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Simulations reset',
                    message: `Removed ${logs} simulated log row(s). Collections queue tasks removed: ${collTasks}. Freeze approval tasks removed: ${tasks}${
                        taskAttempt > tasks ? ` (${taskAttempt - tasks} skipped — permissions or ownership)` : ''
                    }.`,
                    variant: 'success'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message
                    ? e.body.message
                    : e.message || 'Could not reset simulations.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Reset failed',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.resetBusy = false;
        }
    }

    async handleApproveFreezeTask(event) {
        const taskId = event.currentTarget.dataset.taskId;
        if (!taskId) return;
        this.freezeTaskBusyId = taskId;
        try {
            await approveFreezeFromTask({ taskId });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredFreezeTasksResult) {
                await refreshApex(this.wiredFreezeTasksResult);
            }
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Freeze approved',
                    message: 'Membership status updated to Frozen. Command Center metrics will refresh when you return.',
                    variant: 'success'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message ? e.body.message : e.message || 'Could not approve freeze.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Approval failed',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.freezeTaskBusyId = undefined;
        }
    }

    async handleRejectFreezeTask(event) {
        const taskId = event.currentTarget.dataset.taskId;
        if (!taskId) return;
        const ok = window.confirm('Decline this freeze request? The task will be closed without freezing the membership.');
        if (!ok) return;
        this.freezeTaskBusyId = taskId;
        try {
            await rejectFreezeFromTask({ taskId });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredFreezeTasksResult) {
                await refreshApex(this.wiredFreezeTasksResult);
            }
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Request declined',
                    message: 'Freeze approval task closed.',
                    variant: 'neutral'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message ? e.body.message : e.message || 'Could not decline request.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Decline failed',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.freezeTaskBusyId = undefined;
        }
    }

    handleCollActionChange(event) {
        this.selectedCollAction = event.detail.value || '';
    }

    async handleLogCollAction() {
        if (this.collLogActionDisabled || !this.recordId) return;
        this.collActionBusy = true;
        try {
            await recordCollectionsStaffAction({
                membershipId: this.recordId,
                actionApi: this.selectedCollAction
            });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }
            this.selectedCollAction = '';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Collections action logged',
                    message: 'Staff play recorded on membership; completed MEM-COLL task added for audit.',
                    variant: 'success'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message ? e.body.message : e.message || 'Could not log collections action.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Action not logged',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.collActionBusy = false;
        }
    }

    async handleSimulateCollQueue() {
        if (this.collSimQueueDisabled || !this.recordId) return;
        this.collQueueBusy = true;
        try {
            const sim = await simulateCollectionsQueue({ membershipId: this.recordId });
            await refreshApex(this.wiredMember360Result);
            if (this.wiredCollBundleResult) {
                await refreshApex(this.wiredCollBundleResult);
            }
            const n = sim?.tasksCreated ?? 0;
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Collections queue seeded',
                    message: `Open follow-up tasks created (${n}). Exposure aligned to membership record.`,
                    variant: 'success',
                    mode: 'sticky'
                })
            );
        } catch (e) {
            const msg =
                e.body && e.body.message ? e.body.message : e.message || 'Could not seed collections queue.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Queue seed blocked',
                    message: msg,
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        } finally {
            this.collQueueBusy = false;
        }
    }

}
