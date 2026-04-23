// Assign Membership_Hub_Admin to active users whose profile is System Administrator (adjust name if localized).
List<PermissionSet> psRows = [
    SELECT Id FROM PermissionSet WHERE Name = 'Membership_Hub_Admin' LIMIT 1
];
if (psRows.isEmpty()) {
    System.debug('Membership_Hub_Admin permission set not found.');
} else {
    Id psId = psRows[0].Id;
    Set<Id> already = new Set<Id>();
    for (PermissionSetAssignment a : [
        SELECT AssigneeId FROM PermissionSetAssignment WHERE PermissionSetId = :psId
    ]) {
        already.add(a.AssigneeId);
    }

    List<PermissionSetAssignment> insertRows = new List<PermissionSetAssignment>();
    for (User u : [
        SELECT Id FROM User
        WHERE IsActive = true AND Profile.Name = 'System Administrator'
    ]) {
        if (!already.contains(u.Id)) {
            insertRows.add(new PermissionSetAssignment(PermissionSetId = psId, AssigneeId = u.Id));
        }
    }

    if (!insertRows.isEmpty()) {
        Database.SaveResult[] sr = Database.insert(insertRows, false);
        Integer ok = 0;
        for (Integer i = 0; i < sr.size(); i++) {
            if (sr[i].isSuccess()) {
                ok++;
            } else {
                System.debug(
                    'Admin PS skip ' + insertRows[i].AssigneeId + ': ' + sr[i].getErrors()[0].getMessage()
                );
            }
        }
        System.debug('Membership_Hub_Admin assigned to ' + ok + ' System Administrator users.');
    } else {
        System.debug('No new System Administrator users needed Membership_Hub_Admin.');
    }
}
