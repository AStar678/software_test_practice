class BusinessGrant {
  const BusinessGrant({
    required this.permission,
    required this.granted,
    required this.scopeType,
    required this.customerIds,
  });

  final String permission;
  final bool granted;
  final String? scopeType;
  final Set<String> customerIds;

  bool get allCustomers => scopeType == 'all';
}

class BusinessPermissions {
  const BusinessPermissions({
    required this.founder,
    required this.entryVisible,
    required this.grants,
  });

  final bool founder;
  final bool entryVisible;
  final Map<String, BusinessGrant> grants;

  static const customerRead = 'customer_read';
  static const customerWrite = 'customer_write';
  static const businessWrite = 'business_write';
  static const employeeStats = 'employee_stats';

  BusinessGrant? grant(String permission) => grants[permission];

  bool can(String permission) => founder || (grant(permission)?.granted ?? false);

  bool get canReadCustomers =>
      can(customerRead) || can(customerWrite);
  bool get canWriteCustomers => can(customerWrite);
  bool get canWriteBusiness => can(businessWrite);
  bool get canReadBusiness =>
      canReadCustomers || can(businessWrite);
  bool get canViewStats => can(employeeStats);
  bool get canManageGrants => founder;

  bool get hasAnyView =>
      entryVisible &&
      (canReadCustomers || canReadBusiness || canViewStats || canManageGrants);

  factory BusinessPermissions.fromJson(Map<String, Object?> json) {
    final raw = json['permissions'];
    final grants = <String, BusinessGrant>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        grants[entry.key.toString()] = BusinessGrant(
          permission: entry.key.toString(),
          granted: value['granted'] == true,
          scopeType: value['scopeType']?.toString(),
          customerIds: {
            for (final id in (value['customerIds'] as List? ?? const []))
              id.toString(),
          },
        );
      }
    }
    return BusinessPermissions(
      founder: json['founder'] == true,
      entryVisible: json['entryVisible'] == true,
      grants: grants,
    );
  }
}
