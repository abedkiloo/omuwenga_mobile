import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/approvals/presentation/approvals_page.dart';
import '../features/daily_notes/presentation/daily_notes_page.dart';
import '../features/appraisals/presentation/appraisals_page.dart';
import '../features/payroll/presentation/payroll_page.dart';
import '../features/leave/presentation/leave_page.dart';
import '../features/leave/presentation/leave_settings_page.dart';
import '../features/field_loads/presentation/field_loads_page.dart';
import '../features/call_book/presentation/call_book_page.dart';
import '../features/expenses/presentation/expenses_list_page.dart';
import '../features/inventory/presentation/record_delivery_page.dart';
import '../features/dispatch/presentation/dispatch_queue_page.dart';
import '../features/delivery/presentation/delivery_route_page.dart';
import '../features/field_orders/presentation/google_map_pin_picker.dart';
import '../features/field_orders/presentation/map_pin_picker.dart';
import '../features/field_orders/presentation/visit_order_page.dart';
import '../features/auth/application/auth_controller.dart';
import '../features/auth/domain/persona.dart';
import '../features/auth/presentation/change_password_page.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/store_shell.dart';
import '../features/customers/presentation/customer_detail_page.dart';
import '../features/customers/presentation/customer_form_page.dart';
import '../features/customers/presentation/customers_list_page.dart';
import '../features/customers/presentation/debt_management_page.dart';
import '../features/customers/presentation/payment_detail_page.dart';
import '../features/customers/presentation/receive_payment_page.dart';
import '../features/daily_sales/presentation/customer_day_page.dart';
import '../features/daily_sales/presentation/daily_sales_page.dart';
import '../features/about/presentation/about_page.dart';
import '../features/pos/presentation/pos_page.dart';
import '../features/sales_history/presentation/sale_detail_page.dart';
import '../features/sales_history/presentation/sales_history_page.dart';
import '../design_system/branding/brand_logo.dart';
import 'routes.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(authControllerProvider.notifier).bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: BrandLogo(height: 220)));
  }
}

CustomTransitionPage<void> _fadePage({
  required LocalKey key,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: key,
    child: child,
    transitionsBuilder: (context, animation, secondary, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

typedef AuthStateReader = AuthState Function();

GoRouter createAppRouter({
  required AuthStateReader readAuth,
  Listenable? refreshListenable,
  String initialLocation = AppRoutes.splash,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final auth = readAuth();
      final loc = state.matchedLocation;
      final loggingIn = loc == AppRoutes.login;
      final splashing = loc == AppRoutes.splash;

      if (auth.status == AuthStatus.unknown) {
        return splashing ? null : AppRoutes.splash;
      }
      if (!auth.isAuthenticated) {
        return loggingIn ? null : AppRoutes.login;
      }
      final mustChange = auth.session?.profile.mustChangePassword == true;
      final changingPassword = loc == AppRoutes.changePassword;
      if (mustChange) {
        return changingPassword ? null : AppRoutes.changePassword;
      }
      if (changingPassword) {
        return AppRoutes.home;
      }
      if (loggingIn || splashing) {
        return AppRoutes.home;
      }
      final permissions = auth.session?.permissions;
      if (loc == AppRoutes.pos &&
          !(permissions?.canAccessPos ?? false)) {
        return AppRoutes.home;
      }
      if (loc == AppRoutes.customerNew &&
          !(permissions?.canCreateCustomers ?? false)) {
        return AppRoutes.home;
      }
      if (RegExp(r'^/customers/\d+/edit$').hasMatch(loc) &&
          !(permissions?.canEditCustomers ?? false)) {
        return AppRoutes.home;
      }
      if (RegExp(r'^/customers/\d+/settle').hasMatch(loc)) {
        if (!(permissions?.canUpdateDebtManagement ?? false)) {
          return AppRoutes.home;
        }
      } else if (loc.startsWith(AppRoutes.customers) &&
          !(permissions?.canViewCustomers ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.debtors) &&
          !(permissions?.canViewDebtManagement ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.salesHistory) &&
          !(permissions?.canViewSales ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.dailySales)) {
        final session = auth.session;
        final canDaily = session != null &&
            sessionCanViewDailySales(
              permissions: session.permissions,
              profile: session.profile,
              features: session.features,
              isSuperuser: session.user.isSuperuser,
            );
        if (!canDaily) return AppRoutes.home;
      }
      if (loc.startsWith('/visit-orders') &&
          !(permissions?.canPlaceVisitOrders ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.dispatchQueue) &&
          !(permissions?.canDispatch ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.deliveryRoute)) {
        final session = auth.session;
        final canDelivery = permissions?.canAccessDelivery ?? false;
        final canHistory = session != null &&
            sessionCanViewDeliveryHistory(
              permissions: session.permissions,
              profile: session.profile,
              isSuperuser: session.user.isSuperuser,
            );
        if (!canDelivery && !canHistory) {
          return AppRoutes.home;
        }
      }
      if (loc.startsWith(AppRoutes.dailyNotes) &&
          !(permissions?.canViewDailyNotes ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.approvals)) {
        final can =
            (permissions?.canApproveSales ?? false) ||
            (permissions?.canApproveDebtManagement ?? false);
        if (!can) return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.expenses) &&
          !(permissions?.canViewExpenses ?? false) &&
          !(permissions?.canClaimExpenses ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.recordDelivery) &&
          !(permissions?.canRecordDelivery ?? false) &&
          !(auth.session?.user.isSuperuser ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.fieldLoads)) {
        final session = auth.session;
        final allowed = session != null &&
            sessionCanViewFieldLoads(
              permissions: session.permissions,
              features: session.features,
            );
        if (!allowed) return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.callBook)) {
        final session = auth.session;
        final allowed = session != null &&
            sessionCanUseCallBook(
              permissions: session.permissions,
              profile: session.profile,
              features: session.features,
            );
        if (!allowed) return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.payroll) &&
          !(permissions?.canViewPayroll ?? false)) {
        return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.leaveSettings)) {
        if (!(permissions?.canApproveLeave ?? false)) {
          return AppRoutes.home;
        }
      } else if (loc.startsWith(AppRoutes.leave)) {
        final session = auth.session;
        final allowed = (permissions?.canRequestLeave ?? false) &&
            (session?.features.isLeaveRequestsEnabled ?? true);
        if (!allowed) return AppRoutes.home;
      }
      if (loc.startsWith(AppRoutes.appraisals) &&
          !(permissions?.canViewAppraisals ?? false)) {
        return AppRoutes.home;
      }
      // Old deep link / bookmark → About (version + connection check).
      if (loc == AppRoutes.health) {
        return AppRoutes.about;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        pageBuilder: (context, state) =>
            _fadePage(key: state.pageKey, child: const SplashPage()),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (context, state) =>
            _fadePage(key: state.pageKey, child: const LoginPage()),
      ),
      GoRoute(
        path: AppRoutes.changePassword,
        pageBuilder: (context, state) =>
            _fadePage(key: state.pageKey, child: const ChangePasswordPage()),
      ),
      GoRoute(
        path: AppRoutes.about,
        builder: (context, state) => const AboutPage(),
      ),
      GoRoute(
        path: AppRoutes.health,
        redirect: (context, state) => AppRoutes.about,
      ),
      ShellRoute(
        builder: (context, state, child) => StoreShellPage(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (context, state) => const PersonaHomePage(),
          ),
          GoRoute(
            path: AppRoutes.pos,
            builder: (context, state) {
              final saleId = int.tryParse(
                state.uri.queryParameters['sale'] ?? '',
              );
              return PosPage(resumeSaleId: saleId);
            },
          ),
          GoRoute(
            path: AppRoutes.customers,
            builder: (context, state) => const CustomersListPage(),
          ),
          GoRoute(
            path: AppRoutes.customerNew,
            builder: (context, state) {
              final returnToPos =
                  state.uri.queryParameters['returnTo'] == 'pos';
              final initialName = state.uri.queryParameters['name'];
              return CustomerFormPage(
                returnToPos: returnToPos,
                initialName: initialName,
              );
            },
          ),
          GoRoute(
            path: '/customers/:id',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CustomerDetailPage(
                customerId: id,
                initialTab: state.uri.queryParameters['tab'],
              );
            },
          ),
          GoRoute(
            path: '/customers/:id/edit',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return CustomerFormPage(customerId: id);
            },
          ),
          GoRoute(
            path: '/customers/:id/settle',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              final resubmit = int.tryParse(
                state.uri.queryParameters['resubmit'] ?? '',
              );
              return ReceivePaymentPage(
                customerId: id,
                resubmitPendingId: resubmit,
              );
            },
          ),
          GoRoute(
            path: '/payments/:id',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return PaymentDetailPage(paymentId: id);
            },
          ),
          GoRoute(
            path: AppRoutes.debtors,
            builder: (context, state) => DebtManagementPage(
              resubmitPendingId: int.tryParse(
                state.uri.queryParameters['resubmit'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.more,
            builder: (context, state) => const MorePage(),
          ),
          GoRoute(
            path: AppRoutes.approvals,
            builder: (context, state) => const ApprovalsPage(),
          ),
          GoRoute(
            path: AppRoutes.expenses,
            builder: (context, state) => const ExpensesListPage(),
          ),
          GoRoute(
            path: AppRoutes.recordDelivery,
            builder: (context, state) => const RecordDeliveryPage(),
          ),
          GoRoute(
            path: AppRoutes.fieldLoads,
            builder: (context, state) => const FieldLoadsPage(),
          ),
          GoRoute(
            path: AppRoutes.callBook,
            builder: (context, state) => const CallBookPage(),
          ),
          GoRoute(
            path: AppRoutes.salesHistory,
            builder: (context, state) => const SalesHistoryPage(),
          ),
          GoRoute(
            path: '/sales/:id',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return SaleDetailPage(saleId: id);
            },
          ),
          GoRoute(
            path: AppRoutes.dailySales,
            builder: (context, state) => const DailySalesPage(),
          ),
          GoRoute(
            path: '/daily-sales/customer/:customerId',
            builder: (context, state) {
              final id =
                  int.tryParse(state.pathParameters['customerId'] ?? '') ?? 0;
              final date = state.uri.queryParameters['date'] ?? '';
              return CustomerDayPage(customerId: id, date: date);
            },
          ),
          GoRoute(
            path: AppRoutes.siteVisit,
            builder: (context, state) => VisitOrderPage(
              mapBuilder: const bool.fromEnvironment('FLUTTER_TEST')
                  ? fakeMapPinPickerBuilder
                  : googleMapPinPickerBuilder,
            ),
          ),
          GoRoute(
            path: AppRoutes.fieldOrderReview,
            redirect: (context, state) => AppRoutes.siteVisit,
          ),
          GoRoute(
            path: AppRoutes.dispatchQueue,
            builder: (context, state) => const DispatchQueuePage(),
          ),
          GoRoute(
            path: '/dispatch/orders/:id',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return DispatchOrderDetailPage(orderId: id);
            },
          ),
          GoRoute(
            path: AppRoutes.deliveryRoute,
            builder: (context, state) => const DeliveryRoutePage(),
          ),
          GoRoute(
            path: '/delivery/stops/:id',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
              return DeliveryStopPage(stopId: id);
            },
          ),
          GoRoute(
            path: AppRoutes.dailyNotes,
            builder: (context, state) => const DailyNotesPage(),
          ),
          GoRoute(
            path: AppRoutes.appraisals,
            builder: (context, state) => const AppraisalsPage(),
          ),
          GoRoute(
            path: AppRoutes.payroll,
            builder: (context, state) => const PayrollPage(),
          ),
          GoRoute(
            path: AppRoutes.leave,
            builder: (context, state) => const LeavePage(),
          ),
          GoRoute(
            path: AppRoutes.leaveSettings,
            builder: (context, state) => const LeaveSettingsPage(),
          ),
        ],
      ),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final listenable = AuthRouterListenable(ref);
  ref.onDispose(listenable.dispose);
  final router = createAppRouter(
    readAuth: () => ref.read(authControllerProvider),
    refreshListenable: listenable,
  );
  ref.onDispose(router.dispose);
  return router;
});
