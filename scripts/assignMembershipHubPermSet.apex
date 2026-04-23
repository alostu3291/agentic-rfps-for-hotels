// Assign Membership_Hub_Admin to all active users who do not already have it.
// Uses partial success so license-restricted users do not block the rest.

List<PermissionSet> psRows = [
    SELECT Id FROM PermissionSet WHERE Name = 'Membership_Hub_Admin' LIMIT 1
];
if (psRows.isEmpty()) {
    System.debug('Permission set Membership_Hub_Admin not found.');
} else {
    Id psId = psRows[0].Id;
    Set<Id> already = new Set<Id>();
    for (PermissionSetAssignment a : [
        SELECT AssigneeId FROM PermissionSetAssignment WHERE PermissionSetId = :psId
    ]) {
        already.add(a.AssigneeId);
    }

    List<PermissionSetAssignment> insertRows = new List<PermissionSetAssignment>();
    for (User u : [SELECT Id FROM User WHERE IsActive = true]) {
        if (!already.contains(u.Id)) {
            insertRows.add(new PermissionSetAssignment(PermissionSetId = psId, AssigneeId = u.Id));
        }
    }

    if (!insertRows.isEmpty()) {
        Database.SaveResult[] sr = Database.insert(insertRows, false);
        Integer ok = 0;
        Integer fail = 0;
        for (Integer i = 0; i < sr.size(); i++) {
            if (sr[i].isSuccess()) {
                ok++;
            } else {
                fail++;
                System.debug(
                    'Skip user ' + insertRows[i].AssigneeId + ': ' + sr[i].getErrors()[0].getMessage()
                );
            }
        }
        System.debug('Permission set assignments: ' + ok + ' created, ' + fail + ' skipped/failed.');
    } else {
        System.debug('All active users already have Membership_Hub_Admin.');
    }
}
