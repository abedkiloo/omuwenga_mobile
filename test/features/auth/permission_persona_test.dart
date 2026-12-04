import 'package:completebyte_pos_mobile/features/auth/domain/permission_set.dart';
import 'package:completebyte_pos_mobile/features/auth/domain/persona.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PermissionSet', () {
    test('parses grants and canViewDailySales', () {
      final set = PermissionSet.fromJsonList([
        {
          'module': 'sales',
          'action': 'daily_sales',
          'name': 'sales.daily_sales',
        },
        {'module': 'pos', 'action': 'view'},
        {'module': 'customers', 'action': 'view'},
        {'module': 'debt_management', 'action': 'view'},
        {'module': 'debt_management', 'action': 'update'},
      ]);
      expect(set.canViewDailySales, isTrue);
      expect(set.canAccessPos, isTrue);
      expect(set.canViewCustomers, isTrue);
      expect(set.canViewDebtManagement, isTrue);
      expect(set.canUpdateDebtManagement, isTrue);
      expect(set.canApproveDebtManagement, isFalse);
      expect(set.canCreateCustomers, isFalse);
      expect(set.canUpdateCustomers, isFalse);
      expect(set.canEditCustomers, isFalse);
      expect(set.has('sales', 'view'), isFalse);
      expect(set.length, 5);
    });

    test('create and update customer grants', () {
      final set = PermissionSet.fromJsonList([
        {'module': 'customers', 'action': 'create'},
        {'module': 'customers', 'action': 'update'},
      ]);
      expect(set.canCreateCustomers, isTrue);
      expect(set.canUpdateCustomers, isTrue);
      expect(set.canEditCustomers, isTrue);
      expect(
        PermissionSet.fromJsonList([
          {'module': 'customers', 'action': 'create'},
        ]).canEditCustomers,
        isTrue,
      );
      expect(
        PermissionSet([
          const PermissionGrant(module: 'sales', action: 'refund'),
        ]).canRefundSales,
        isTrue,
      );
      expect(
        PermissionSet([
          const PermissionGrant(module: 'sales', action: 'rollback'),
        ]).canRollbackSales,
        isTrue,
      );
      expect(PermissionSet(const []).canRollbackSales, isFalse);
      expect(
        PermissionSet([
          const PermissionGrant(module: 'debt_management', action: 'approve'),
        ]).canApproveDebtManagement,
        isTrue,
      );
      expect(PermissionSet.fromJsonList(null).isEmpty, isTrue);
      expect(
        PermissionSet.fromJsonList([
          {'module': 'daily_notes', 'action': 'view'},
          Map<dynamic, dynamic>.from({
            'module': 'daily_notes',
            'action': 'create',
          }),
        ]).canCreateDailyNotes,
        isTrue,
      );
    });

    test('canViewSales and Map grants', () {
      final set = PermissionSet.fromJsonList([
        {'module': 'sales', 'action': 'view'},
      ]);
      expect(set.canViewSales, isTrue);
      expect(
        PermissionSet.fromJsonList([
          {'module': 'sales', 'action': 'approve'},
        ]).canApproveSales,
        isTrue,
      );
      expect(PermissionSet.fromJsonList(null).canApproveSales, isFalse);
      expect(
        PermissionGrant.fromJson({'module': 'a', 'action': 'b'}).key,
        'a.b',
      );
    });

    test('dispatch and visit-order grants', () {
      final dispatch = PermissionSet.fromJsonList([
        {'module': 'dispatch', 'action': 'view'},
        {'module': 'dispatch', 'action': 'update'},
      ]);
      expect(dispatch.canDispatch, isTrue);
      expect(dispatch.canUpdateDispatch, isTrue);

      final viewOnly = PermissionSet.fromJsonList([
        {'module': 'dispatch', 'action': 'view'},
      ]);
      expect(viewOnly.canDispatch, isTrue);
      expect(viewOnly.canUpdateDispatch, isFalse);

      final updateOnly = PermissionSet.fromJsonList([
        {'module': 'dispatch', 'action': 'update'},
      ]);
      expect(updateOnly.canDispatch, isFalse);
      expect(updateOnly.canUpdateDispatch, isTrue);

      final sales = PermissionSet.fromJsonList([
        {'module': 'sales', 'action': 'view'},
      ]);
      expect(sales.canPlaceVisitOrders, isTrue);

      final posOnly = PermissionSet.fromJsonList([
        {'module': 'pos', 'action': 'view'},
      ]);
      expect(posOnly.canPlaceVisitOrders, isTrue);

      final neither = PermissionSet.fromJsonList([
        {'module': 'delivery', 'action': 'view'},
      ]);
      expect(neither.canPlaceVisitOrders, isFalse);

      final notes = PermissionSet.fromJsonList([
        {'module': 'daily_notes', 'action': 'view'},
        {'module': 'daily_notes', 'action': 'create'},
        {'module': 'daily_notes', 'action': 'update'},
        {'module': 'daily_notes', 'action': 'view_all'},
      ]);
      expect(notes.canViewDailyNotes, isTrue);
      expect(notes.canCreateDailyNotes, isTrue);
      expect(notes.canUpdateDailyNotes, isTrue);
      expect(notes.canViewAllDailyNotes, isTrue);
      expect(PermissionSet(const []).canViewDailyNotes, isFalse);
      expect(
        PermissionSet.fromJsonList([
          {'module': 'sales', 'action': 'view'},
        ]).canViewDailyNotes,
        isTrue,
      );
      expect(
        PermissionSet.fromJsonList([
          {'module': 'pos', 'action': 'view'},
        ]).canViewDailyNotes,
        isTrue,
      );

      final byName = PermissionSet.fromJsonList([
        {'module': '', 'action': '', 'name': 'dispatch.view'},
      ]);
      expect(byName.canDispatch, isTrue);
    });
  });

  group('resolvePersona', () {
    test('super admin and manager and cashier', () {
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'cashier',
            isSuperAdmin: true,
            isAdmin: false,
            isManager: false,
          ),
          permissions: PermissionSet(const []),
        ),
        AppPersona.admin,
      );
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'manager',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: true,
          ),
          permissions: PermissionSet(const []),
        ),
        AppPersona.manager,
      );
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'cashier',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: PermissionSet(const []),
        ),
        AppPersona.cashier,
      );
    });

    test('custom role with daily_sales maps to manager', () {
      final perms = PermissionSet([
        const PermissionGrant(module: 'sales', action: 'daily_sales'),
      ]);
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'custom',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: perms,
        ),
        AppPersona.manager,
      );
    });

    test('isSuperuser flag wins', () {
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'cashier',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: PermissionSet(const []),
          isSuperuser: true,
        ),
        AppPersona.admin,
      );
    });

    test('dispatcher persona from dispatch grants', () {
      final perms = PermissionSet([
        const PermissionGrant(module: 'dispatch', action: 'view'),
        const PermissionGrant(module: 'dispatch', action: 'update'),
      ]);
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'dispatcher',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: perms,
        ),
        AppPersona.dispatcher,
      );
    });

    test('delivery driver persona from delivery grants', () {
      final perms = PermissionSet([
        const PermissionGrant(module: 'delivery', action: 'view'),
        const PermissionGrant(module: 'delivery', action: 'update'),
      ]);
      expect(perms.canAccessDelivery, isTrue);
      expect(perms.canUpdateDelivery, isTrue);
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'delivery',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: perms,
        ),
        AppPersona.deliveryDriver,
      );
    });

    test('sales with delivery still uses cashier home', () {
      final perms = PermissionSet([
        const PermissionGrant(module: 'pos', action: 'view'),
        const PermissionGrant(module: 'sales', action: 'view'),
        const PermissionGrant(module: 'delivery', action: 'view'),
        const PermissionGrant(module: 'delivery', action: 'update'),
      ]);
      expect(perms.canAccessDelivery, isTrue);
      expect(perms.canAccessPos, isTrue);
      expect(
        resolvePersona(
          profile: const UserProfileSnapshot(
            role: 'cashier',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          permissions: perms,
        ),
        AppPersona.cashier,
      );
    });

    test('sessionCanViewDeliveryHistory for manager admin and grant', () {
      expect(
        PermissionSet([
          const PermissionGrant(module: 'delivery', action: 'history'),
        ]).canViewDeliveryHistory,
        isTrue,
      );
      expect(PermissionSet(const []).canViewDeliveryHistory, isFalse);
      expect(
        sessionCanViewDeliveryHistory(
          permissions: PermissionSet(const []),
          profile: const UserProfileSnapshot(
            role: 'manager',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: true,
            roleDisplay: 'Manager',
          ),
        ),
        isTrue,
      );
      expect(
        sessionCanViewDeliveryHistory(
          permissions: PermissionSet(const []),
          profile: const UserProfileSnapshot(
            role: 'manager',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: true,
            roleDisplay: 'Dispatcher',
          ),
        ),
        isFalse,
      );
      expect(
        sessionCanViewDeliveryHistory(
          permissions: PermissionSet(const []),
          profile: const UserProfileSnapshot(
            role: 'admin',
            isSuperAdmin: false,
            isAdmin: true,
            isManager: false,
          ),
        ),
        isTrue,
      );
      expect(
        sessionCanViewDeliveryHistory(
          permissions: PermissionSet(const []),
          profile: const UserProfileSnapshot(
            role: 'cashier',
            isSuperAdmin: false,
            isAdmin: false,
            isManager: false,
          ),
          isSuperuser: true,
        ),
        isTrue,
      );
      expect(
        UserProfileSnapshot.fromJson({
          'role': 'manager',
          'custom_role': {'name': 'Manager'},
        }).roleDisplay,
        'Manager',
      );
    });
  });

  test('phone M-Pesa screenshot is required for managers and Sales Personnel', () {
    final sales = UserProfileSnapshot.fromJson({
      'role': 'cashier',
      'custom_role': {'name': 'Sales Personnel'},
    });
    final manager = UserProfileSnapshot.fromJson({
      'role': 'manager',
      'custom_role': {'name': 'Manager'},
    });
    expect(isSalesPersonnelProfile(sales), isTrue);
    expect(isSalesPersonnelProfile(manager), isFalse);
    expect(mobileMpesaScreenshotRequired(null), isTrue);
    expect(mobileMpesaScreenshotRequired(sales), isTrue);
    expect(mobileMpesaScreenshotRequired(manager), isTrue);
    expect(salesAgentCannotVoidSale(sales), isTrue);
    expect(salesAgentCannotVoidSale(manager), isFalse);
    expect(
      salesAgentCannotVoidSale(
        UserProfileSnapshot.fromJson({
          'role': 'field_sales',
          'custom_role': {'name': 'Field Sales'},
        }),
      ),
      isTrue,
    );
  });

  test('only a Super Admin can set cost on the phone', () {
    const manager = UserProfileSnapshot(
      role: 'manager',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: true,
      roleDisplay: 'Manager',
    );
    const roleAdmin = UserProfileSnapshot(
      role: 'super_admin',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: false,
      roleDisplay: 'Super Admin',
    );
    expect(sessionCanSetCost(profile: manager), isFalse);
    expect(sessionCanSetCost(profile: manager, isSuperuser: true), isTrue);
    expect(sessionCanSetCost(profile: roleAdmin), isTrue);
    expect(
      sessionMaySeeCost(
        profile: manager,
        permissions: PermissionSet(const []),
      ),
      isFalse,
    );
    expect(
      sessionMaySeeCost(
        profile: const UserProfileSnapshot(
          role: 'admin',
          isSuperAdmin: false,
          isAdmin: true,
          isManager: false,
          roleDisplay: 'Admin',
        ),
        permissions: PermissionSet(const []),
      ),
      isTrue,
    );
    expect(
      sessionMaySeeCost(
        profile: manager,
        permissions: PermissionSet(const [
          PermissionGrant(module: 'products', action: 'view_cost'),
        ]),
      ),
      isTrue,
    );
    const sales = UserProfileSnapshot(
      role: 'cashier',
      isSuperAdmin: false,
      isAdmin: false,
      isManager: false,
      roleDisplay: 'Sales Personnel',
    );
    expect(
      sessionMaySeeCost(
        profile: sales,
        permissions: PermissionSet(const []),
      ),
      isFalse,
    );
    expect(salesAgentCannotVoidSale(sales), isTrue);
    expect(
      sessionMaySeeCost(
        profile: sales,
        permissions: PermissionSet(const [
          PermissionGrant(module: 'reports', action: 'profit'),
        ]),
      ),
      isTrue,
    );
  });
}
