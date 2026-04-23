import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getRecentAgentLogs from '@salesforce/apex/MembershipCommandCenterController.getRecentAgentLogs';

export default class MembershipAgentTimeline extends LightningElement {
    @api recordId;
    wiredLogsResult;
    logs = [];
    error;

    @wire(getRecentAgentLogs, { membershipId: '$recordId' })
    wiredLogs(result) {
        this.wiredLogsResult = result;
        if (result.data) {
            this.logs = result.data.map(this.decorateRow);
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error;
            this.logs = [];
        }
    }

    decorateRow(row) {
        const sev = row.Severity__c || 'Info';
        return {
            ...row,
            cardClass: 'mat-card mat-card_' + sev.toLowerCase(),
            roleClass: 'mat-role mat-role_' + (row.Agent_Role__c || 'System').replace(/[^a-zA-Z]/g, '_'),
            timeFormatted: row.CreatedDate ? new Date(row.CreatedDate).toLocaleString() : ''
        };
    }

    get hasLogs() {
        return this.logs && this.logs.length > 0;
    }

    async handleRefresh() {
        await refreshApex(this.wiredLogsResult);
    }
}
