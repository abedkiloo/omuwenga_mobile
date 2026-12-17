class PermissionGrant {
  const PermissionGrant({
    required this.module,
    required this.action,
    this.name,
  });

  final String module;
  final String action;
  final String? name;

  factory PermissionGrant.fromJson(Map<String, dynamic> json) {
    return PermissionGrant(
      module: (json['module'] ?? '').toString(),
      action: (json['action'] ?? '').toString(),
      name: json['name']?.toString(),
    );
  }

  String get key => '$module.$action';
}

/// Mirrors web `hasPermission` / nav gates in `fe/src/utils/roleAccess.js`.
class PermissionSet {
  PermissionSet(Iterable<PermissionGrant> grants)
    : _keys = {
        for (final g in grants) ...[
          g.key,
          if (g.name != null && g.name!.trim().isNotEmpty) g.name!.trim(),
        ],
      };

  factory PermissionSet.fromJsonList(List<dynamic>? raw) {
    if (raw == null) return PermissionSet(const []);
    final grants = <PermissionGrant>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        grants.add(PermissionGrant.fromJson(item));
      } else if (item is Map) {
        grants.add(PermissionGrant.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return PermissionSet(grants);
  }

  final Set<String> _keys;

  /// Same as FE: `module.action` name or module+action pair.
  bool has(String module, String action) => _keys.contains('$module.$action');

  /// Raw permission for daily sales (own day via sales.view, or tracker grant).
  /// Prefer [sessionCanViewDailySales] — managers need `sales.daily_sales`.
  bool get canViewDailySales =>
      has('sales', 'view') || has('sales', 'daily_sales');
  bool get canAccessPos => has('pos', 'view') || has('pos', 'create');
  bool get canViewCustomers => has('customers', 'view');
  bool get canCreateCustomers => has('customers', 'create');
  bool get canUpdateCustomers => has('customers', 'update');

  /// Field staff who can register dukas can also fix details from the app.
  bool get canEditCustomers => canUpdateCustomers || canCreateCustomers;
  bool get canViewDebtManagement => has('debt_management', 'view');
  bool get canUpdateDebtManagement => has('debt_management', 'update');
  bool get canApproveDebtManagement => has('debt_management', 'approve');
  bool get canViewSales => has('sales', 'view');
  bool get canApproveSales => has('sales', 'approve');
  bool get canViewAllSales => has('sales', 'view_all');
  bool get canRefundSales => has('sales', 'refund');
  bool get canRollbackSales => has('sales', 'rollback');

  /// Visit / field orders — normal sales users with POS or sales access.
  bool get canPlaceVisitOrders =>
      canAccessPos || canViewSales || has('sales', 'create');

  /// Field orders pack queue — FE nav: Field → Field orders (dispatch.view).
  bool get canDispatch => has('dispatch', 'view');

  /// Mark ready / assign — FE Field orders: dispatch.update.
  bool get canUpdateDispatch => has('dispatch', 'update');

  bool get canAccessDelivery =>
      has('delivery', 'view') || has('delivery', 'update');
  bool get canUpdateDelivery => has('delivery', 'update');
  bool get canViewDeliveryHistory => has('delivery', 'history');

  bool get canViewDailyNotes =>
      has('daily_notes', 'view') || canViewSales || canAccessPos;
  bool get canCreateDailyNotes =>
      has('daily_notes', 'create') || canViewSales || canAccessPos;
  bool get canUpdateDailyNotes =>
      has('daily_notes', 'update') || canViewSales || canAccessPos;
  bool get canViewAllDailyNotes => has('daily_notes', 'view_all');
  bool get canViewAppraisals =>
      has('appraisals', 'view') || canViewSales || canAccessPos;
  bool get canManageAppraisals => has('appraisals', 'manage');
  bool get canViewAllAppraisals => has('appraisals', 'view_all');

  /// Own pay / locked payslips (`payroll.view_own`) or full payroll view.
  bool get canViewPayroll =>
      has('payroll', 'view_own') || has('payroll', 'view');

  /// Ask for a day off or sick day (`employees.leave_request`).
  bool get canRequestLeave => has('employees', 'leave_request');

  /// Approve/decline leave and open leave settings (`employees.leave_approve`).
  bool get canApproveLeave => has('employees', 'leave_approve');

  /// Record a stock delivery. Cost is still set later by a Super Admin.
  bool get canRecordDelivery => has('inventory', 'create');

  bool get canViewExpenses => has('expenses', 'view');
  bool get canCreateExpenses => has('expenses', 'create');

  /// File a claim for money this person spent.
  bool get canClaimExpenses => has('expenses', 'claim');

  /// Approve or return someone else's expense claim.
  bool get canDecideExpenseClaims => has('expenses', 'claim_approve');
  bool get canUpdateExpenses => has('expenses', 'update');
  bool get canDeleteExpenses => has('expenses', 'delete');

  /// See a field load, sell from it, and submit the return count.
  bool get canViewFieldLoad => has('agents', 'field_load');

  /// Write a field load for yourself (awaits manager approval unless you can approve).
  bool get canIssueFieldLoad => has('agents', 'field_load_issue');

  /// Shared call centre. Field Sales do not receive this permission.
  bool get canUseCallBook => has('customers', 'call_book');

  /// Approve written quantities or accept/send back a return count.
  bool get canApproveFieldLoad => has('agents', 'field_load_approve');

  bool get isEmpty => _keys.isEmpty;
  int get length => _keys.length;
}
