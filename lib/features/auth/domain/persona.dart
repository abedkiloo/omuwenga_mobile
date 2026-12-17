import 'module_features.dart';
import 'permission_set.dart';

/// Mobile home persona — store roles only.
enum AppPersona {
  cashier,
  manager,

  /// Super admin uses manager-style attention home on mobile.
  admin,
  dispatcher,
  deliveryDriver,
}

class UserProfileSnapshot {
  const UserProfileSnapshot({
    required this.role,
    required this.isSuperAdmin,
    required this.isAdmin,
    required this.isManager,
    this.roleDisplay,
    this.mustChangePassword = false,
  });

  final String role;
  final bool isSuperAdmin;
  final bool isAdmin;
  final bool isManager;
  final String? roleDisplay;
  final bool mustChangePassword;

  factory UserProfileSnapshot.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const UserProfileSnapshot(
        role: 'cashier',
        isSuperAdmin: false,
        isAdmin: false,
        isManager: false,
      );
    }
    return UserProfileSnapshot(
      role: (json['role'] ?? 'cashier').toString(),
      isSuperAdmin: json['is_super_admin'] == true,
      isAdmin: json['is_admin'] == true,
      isManager: json['is_manager'] == true,
      roleDisplay: _roleDisplay(json),
      mustChangePassword:
          json['must_change_password'] == true ||
          json['mustChangePassword'] == true,
    );
  }

  UserProfileSnapshot copyWith({bool? mustChangePassword}) {
    return UserProfileSnapshot(
      role: role,
      isSuperAdmin: isSuperAdmin,
      isAdmin: isAdmin,
      isManager: isManager,
      roleDisplay: roleDisplay,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    );
  }
}

/// Maps backend profile flags/roles → mobile persona home.
AppPersona resolvePersona({
  required UserProfileSnapshot profile,
  required PermissionSet permissions,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin) {
    return AppPersona.admin;
  }
  if (profile.isManager ||
      profile.role == 'manager' ||
      profile.role == 'admin') {
    return AppPersona.manager;
  }
  if (permissions.canDispatch &&
      !permissions.canAccessPos &&
      !permissions.canPlaceVisitOrders &&
      !permissions.canAccessDelivery) {
    return AppPersona.dispatcher;
  }
  if (permissions.canAccessDelivery &&
      !permissions.canAccessPos &&
      !permissions.canPlaceVisitOrders) {
    return AppPersona.deliveryDriver;
  }
  if (profile.role == 'cashier' ||
      profile.role == 'sales' ||
      profile.role == 'field_sales') {
    return AppPersona.cashier;
  }
  // Permission heuristic for custom roles.
  if (permissions.has('sales', 'daily_sales') ||
      permissions.has('reports', 'view')) {
    return AppPersona.manager;
  }
  if (permissions.canDispatch) {
    return AppPersona.dispatcher;
  }
  if (permissions.canAccessDelivery) {
    return AppPersona.deliveryDriver;
  }
  return AppPersona.cashier;
}

String? _roleDisplay(Map<String, dynamic> json) {
  final display = json['role_display']?.toString();
  if (display != null && display.trim().isNotEmpty) return display;
  final custom = json['custom_role'];
  if (custom is Map) {
    final name = custom['name']?.toString();
    if (name != null && name.trim().isNotEmpty) return name;
  }
  return display;
}

/// True when the signed-in job is Sales Personnel.
///
/// [profile.roleDisplay] is the custom role name, 0–150 characters.
/// A missing display uses the legacy [UserProfileSnapshot.role].
bool isSalesPersonnelProfile(UserProfileSnapshot profile) {
  final display = (profile.roleDisplay ?? '').trim().toLowerCase();
  if (display == 'sales personnel') return true;
  return profile.role.trim().toLowerCase() == 'sales';
}

/// Phone M-Pesa/till collection always needs a payment screenshot.
///
/// Managers, cashiers, and Sales Personnel must attach the till or bank
/// confirmation image when collecting M-Pesa now. [profile] is unused and
/// kept so call sites stay stable.
bool mobileMpesaScreenshotRequired(UserProfileSnapshot? profile) {
  return true;
}

/// Sales Personnel and Field Sales do not void a sale from the phone.
///
/// [profile] is the signed-in job. A blank name is not a sales agent.
/// Returns true when Void / refund must stay hidden. No writes.
bool salesAgentCannotVoidSale(UserProfileSnapshot profile) {
  return isSalesPersonnelProfile(profile) || isFieldSalesProfile(profile);
}

/// True when the signed-in job is Field Sales (API scopes customers to ones they onboarded).
bool isFieldSalesProfile(UserProfileSnapshot profile) {
  final display = (profile.roleDisplay ?? '').trim().toLowerCase();
  if (display == 'field sales' || display == 'field agent') return true;
  final legacy = profile.role.trim().toLowerCase();
  return legacy == 'field_sales' || legacy == 'field_agent';
}

const _deliveryHistoryRoles = {
  'Super Admin',
  'Manager',
  'Admin',
  'Administrator',
};

/// Past routes: Super Admin / Manager / Admin, or `delivery.history`.
bool sessionCanViewDeliveryHistory({
  required PermissionSet permissions,
  required UserProfileSnapshot profile,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin) return true;
  if (permissions.canViewDeliveryHistory) return true;
  final name = (profile.roleDisplay ?? '').trim();
  if (_deliveryHistoryRoles.contains(name)) return true;
  if (profile.role == 'super_admin' || profile.role == 'admin') return true;
  return false;
}

/// Cost on a product or a size is typed only by a Super Admin.
///
/// [profile] is the signed-in person's role. [isSuperuser] is the Django flag.
/// Returns true for that flag, the super_admin role, or the Super Admin name.
/// A manager returns false. Seeing cost is [sessionMaySeeCost].
bool sessionCanSetCost({
  required UserProfileSnapshot profile,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin) return true;
  if (profile.role == 'super_admin') return true;
  return (profile.roleDisplay ?? '').trim() == 'Super Admin';
}

/// Same cost rule as the shop screens.
///
/// An admin or super admin may see cost. Any other job may see it only when
/// [permissions] include `products.view_cost` or `reports.profit`. A manager
/// and a sales person return false until that box is checked. No writes.
bool sessionMaySeeCost({
  required UserProfileSnapshot profile,
  required PermissionSet permissions,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin) return true;
  final role = profile.role.trim().toLowerCase();
  if (role == 'admin' || role == 'super_admin') return true;
  final name = (profile.roleDisplay ?? '').trim();
  if (name == 'Super Admin' || name == 'Admin' || name == 'Administrator') {
    return true;
  }
  return permissions.has('products', 'view_cost') ||
      permissions.has('reports', 'profit');
}

bool sessionCanAdminReturnSale({
  required UserProfileSnapshot profile,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin || profile.isAdmin) return true;
  final role = profile.role;
  return role == 'admin' || role == 'super_admin';
}

/// Shop settings (leave allowance, modules, store) — Admin / Super Admin only.
///
/// Mirrors web ``isAdminOrSuperAdminFromStorage`` / BE
/// ``user_has_admin_checker_override``. Managers who only approve leave do not
/// configure settings.
bool sessionIsAdminOrSuperAdmin({
  required UserProfileSnapshot profile,
  bool isSuperuser = false,
}) {
  if (isSuperuser || profile.isSuperAdmin || profile.isAdmin) return true;
  final role = profile.role.trim().toLowerCase();
  if (role == 'admin' || role == 'super_admin') return true;
  final name = (profile.roleDisplay ?? '').trim();
  return name == 'Super Admin' ||
      name == 'Admin' ||
      name == 'Administrator';
}

/// Store Manager role (not admin / super admin).
bool isStoreManagerProfile(UserProfileSnapshot profile) {
  if (profile.isSuperAdmin || profile.isAdmin) return false;
  if (profile.role == 'manager') return true;
  final name = (profile.roleDisplay ?? '').trim();
  return name == 'Manager';
}

/// Daily sales nav/route: Module Settings flag + role-aware permission.
///
/// - Off when Module Settings → Daily sales tracker is disabled.
/// - Managers need explicit `sales.daily_sales` (not sales.view alone).
/// - Cashiers / field staff open their own day with `sales.view`.
bool sessionCanViewDailySales({
  required PermissionSet permissions,
  required UserProfileSnapshot profile,
  ModuleFeatures features = ModuleFeatures.empty,
  bool isSuperuser = false,
}) {
  if (!features.isDailySalesEnabled) return false;
  if (isSuperuser || profile.isSuperAdmin) return true;
  if (permissions.has('sales', 'daily_sales')) return true;
  if (isStoreManagerProfile(profile)) return false;
  return permissions.has('sales', 'view');
}

/// Field load nav and route. Needs the permission and the sales feature.
///
/// Superusers still need the feature flag, which defaults on when the store
/// has not turned it off. Returns false when [permissions] lack
/// `agents.field_load` or the feature is disabled.
bool sessionCanViewFieldLoads({
  required PermissionSet permissions,
  ModuleFeatures features = ModuleFeatures.empty,
}) {
  if (!features.isFieldLoadEnabled) return false;
  return permissions.canViewFieldLoad;
}

/// Call centre on the phone. Field Sales stay out, matching the web nav.
///
/// Returns false when the job is Field Sales, the feature is off, or the
/// permission `customers.call_book` is missing. The feature defaults on.
bool sessionCanUseCallBook({
  required PermissionSet permissions,
  required UserProfileSnapshot profile,
  ModuleFeatures features = ModuleFeatures.empty,
}) {
  if (isFieldSalesProfile(profile)) return false;
  if (!features.isCallBookEnabled) return false;
  return permissions.canUseCallBook;
}
