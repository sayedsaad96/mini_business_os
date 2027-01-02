import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../core/config/activation_mode.dart';
import '../core/database/app_database.dart';
import '../core/database/migrations/database_migration_exception.dart';
import '../core/design/app_icons.dart';
import '../core/di/injection.dart';
import '../features/activation/domain/repositories/activation_repository.dart';
import '../features/activation/data/repositories/activation_repository_impl.dart';
import '../features/activation/presentation/screens/subscription_restricted_screen.dart';
import '../features/activation/presentation/screens/activation_screen.dart';
import '../features/products/presentation/screens/catalog_setup_screen.dart';
import '../features/products/presentation/screens/products_list_screen.dart';
import '../features/products/presentation/screens/product_form_screen.dart';
import '../features/inventory/presentation/screens/inventory_screen.dart';
import '../features/inventory/presentation/screens/warehouses_screen.dart';
import '../features/manufacturing/presentation/screens/bom_form_screen.dart';
import '../features/manufacturing/presentation/screens/bom_list_screen.dart';
import '../features/manufacturing/presentation/screens/mrp_planner_screen.dart';
import '../features/manufacturing/presentation/screens/work_order_detail_screen.dart';
import '../features/manufacturing/presentation/screens/work_order_form_screen.dart';
import '../features/manufacturing/presentation/screens/work_orders_list_screen.dart';
import '../features/parties/domain/models/party_transaction.dart';
import '../features/parties/presentation/screens/parties_list_screen.dart';
import '../features/parties/presentation/screens/cheques_screen.dart';
import '../features/parties/presentation/screens/customer_form_screen.dart';
import '../features/parties/presentation/screens/supplier_form_screen.dart';
import '../features/parties/presentation/screens/party_detail_screen.dart';
import '../features/sales/presentation/screens/pos_screen.dart';
import '../features/sales/presentation/screens/sales_list_screen.dart';
import '../features/sales/presentation/screens/sale_detail_screen.dart';
import '../features/purchases/domain/models/purchase_prefill.dart';
import '../features/purchases/presentation/screens/purchase_form_screen.dart';
import '../features/purchases/presentation/screens/purchases_list_screen.dart';
import '../features/purchases/presentation/screens/purchase_detail_screen.dart';
import '../features/parties/presentation/screens/receipt_voucher_screen.dart';
import '../features/parties/presentation/screens/disbursement_voucher_screen.dart';
import '../features/expenses/presentation/screens/expense_form_screen.dart';
import '../features/expenses/presentation/screens/expenses_list_screen.dart';
import '../features/shifts/presentation/screens/cash_shift_screen.dart';
import '../features/returns/presentation/screens/returns_list_screen.dart';
import '../features/returns/presentation/screens/return_form_screen.dart';
import '../features/returns/presentation/screens/exchange_screen.dart';
import '../features/auth/presentation/screens/staff_management_screen.dart';
import '../features/auth/presentation/screens/policy_settings_screen.dart';
import '../features/auth/presentation/screens/approval_audit_screen.dart';
import '../features/auth/presentation/cubit/approval_audit_cubit.dart';
import '../features/auth/presentation/cubit/policy_settings_cubit.dart';
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../features/auth/presentation/cubit/staff_auth_state.dart';
import '../features/auth/presentation/cubit/staff_management_cubit.dart';
import '../features/auth/presentation/dialogs/staff_switch_dialog.dart';
import '../features/auth/domain/services/staff_auth_service.dart';
import '../features/auth/domain/services/staff_access_authorizer.dart';
import '../features/auth/domain/models/app_capability.dart';
import '../features/auth/domain/models/staff_session.dart';
import '../features/reports/presentation/screens/reports_dashboard_screen.dart';
import '../features/backup/presentation/screens/backup_recovery_screen.dart';
import '../features/settings/presentation/screens/merchant_settings_screen.dart';
import '../features/help/presentation/screens/user_guide_screen.dart';
import '../features/owner/presentation/widgets/owner_shell_screen.dart';
import 'app_strings.dart';
import 'screens/merchant_home_screen.dart';
import 'screens/splash_screen.dart';

final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();

Future<String?> _redirectProduction(GoRouterState state) async {
  final location = state.uri.path;
  if (!getIt.isRegistered<ActivationRepository>()) {
    return location == '/activation' ? null : '/activation';
  }
  bool authorized;
  try {
    authorized = await getIt<ActivationRepository>().isSessionAuthorized();
  } on DatabaseMigrationException {
    return location == '/' ? null : '/';
  } catch (_) {
    authorized = false;
  }
  if (!authorized) {
    final repository = getIt<ActivationRepository>();
    var restricted = false;
    try {
      restricted = repository is SubscriptionRestrictionRepository &&
          await (repository as SubscriptionRestrictionRepository).isSubscriptionRestricted();
    } catch (_) {
      restricted = false;
    }
    final destination = restricted ? '/subscription-restricted' : '/activation';
    return location == destination ? null : destination;
  }
  final isOwnerOnly = await getIt<ActivationRepository>().isOwnerOnlyDevice();
  final homeDestination = isOwnerOnly ? '/owner' : '/home';
  if (location == '/activation' || location == '/subscription-restricted') {
    return homeDestination;
  }
  if (isOwnerOnly && (location == '/home' || location == '/pos')) {
    return '/owner';
  }
  return null;
}

GoRouter createAppRouter({
  String initialLocation = '/',
  ActivationMode activationMode = buildActivationMode,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    observers: [appRouteObserver],
    refreshListenable: getIt.isRegistered<ActivationRepository>()
        ? getIt<ActivationRepository>().statusChanges
        : null,
    redirect: (context, state) {
      if (buildActivationMode.allowsDemo && activationMode.allowsDemo) {
        return null;
      }
      return _redirectProduction(state);
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/activation',
        builder: (context, state) => ActivationScreen(mode: activationMode),
      ),
      GoRoute(
        path: '/subscription-restricted',
        builder: (context, state) => const SubscriptionRestrictedScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (context, state) => const MerchantHomeScreen(),
      ),
      GoRoute(
        path: '/products',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewProducts,
          promptAr: 'سجّل الدخول لعرض الأصناف',
          promptEn: 'Sign in to view products',
          builder: (_) => const ProductsListScreen(),
        ),
      ),
      GoRoute(
        path: '/products/catalog-setup',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageProducts,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة التصنيفات والوحدات',
          promptEn:
              'Sign in with an authorized account to manage categories and units',
          builder: (_) => const CatalogSetupScreen(),
        ),
      ),
      GoRoute(
        path: '/products/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageProducts,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة الأصناف',
          promptEn: 'Sign in with an authorized account to manage products',
          builder: (_) => const ProductFormScreen(),
        ),
      ),
      GoRoute(
        path: '/products/:id/edit',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageProducts,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة الأصناف',
          promptEn: 'Sign in with an authorized account to manage products',
          builder: (_) => ProductFormScreen(
            productId: state.pathParameters['id'],
          ),
        ),
      ),
      GoRoute(
        path: '/inventory',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewInventory,
          promptAr: 'سجّل الدخول لعرض المخزون',
          promptEn: 'Sign in to view inventory',
          builder: (_) => const InventoryScreen(),
        ),
      ),
      GoRoute(
        path: '/inventory/warehouses',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewInventory,
          promptAr: 'سجّل الدخول لعرض المخازن',
          promptEn: 'Sign in to view warehouses',
          builder: (_) => const WarehousesScreen(),
        ),
      ),
      GoRoute(
        path: '/manufacturing/boms',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewManufacturing,
          promptAr: 'سجّل الدخول لعرض الوصفات',
          promptEn: 'Sign in to view bills of materials',
          builder: (_) => const BomListScreen(),
        ),
      ),
      GoRoute(
        path: '/manufacturing/boms/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageManufacturing,
          promptAr: 'سجّل الدخول لإدارة الوصفات',
          promptEn: 'Sign in to manage bills of materials',
          builder: (_) => const BomFormScreen(),
        ),
      ),
      GoRoute(
        path: '/manufacturing/boms/:id/edit',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageManufacturing,
          promptAr: 'سجّل الدخول لتعديل الوصفة',
          promptEn: 'Sign in to edit bill of materials',
          builder: (_) => BomFormScreen(
            bomId: state.pathParameters['id'],
            createNewVersion: state.uri.queryParameters['newVersion'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/manufacturing/orders',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewManufacturing,
          promptAr: 'سجّل الدخول لعرض أوامر التشغيل',
          promptEn: 'Sign in to view work orders',
          builder: (_) => const WorkOrdersListScreen(),
        ),
      ),
      GoRoute(
        path: '/manufacturing/orders/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageManufacturing,
          promptAr: 'سجّل الدخول لإنشاء أمر تشغيل',
          promptEn: 'Sign in to create a work order',
          builder: (_) => const WorkOrderFormScreen(),
        ),
      ),
      GoRoute(
        path: '/manufacturing/orders/:id',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewManufacturing,
          promptAr: 'سجّل الدخول لعرض أمر التشغيل',
          promptEn: 'Sign in to view work order',
          builder: (_) =>
              WorkOrderDetailScreen(orderId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/manufacturing/mrp',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewManufacturing,
          promptAr: 'سجّل الدخول لعرض تخطيط الاحتياجات',
          promptEn: 'Sign in to view material planning',
          builder: (_) => const MrpPlannerScreen(),
        ),
      ),
      GoRoute(
        path: '/parties',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewParties,
          promptAr: 'سجّل الدخول لعرض العملاء والموردين',
          promptEn: 'Sign in to view customers and suppliers',
          builder: (_) => const PartiesListScreen(),
        ),
      ),
      GoRoute(
        path: '/parties/customers/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageParties,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة العملاء',
          promptEn: 'Sign in with an authorized account to manage customers',
          builder: (_) => const CustomerFormScreen(),
        ),
      ),
      GoRoute(
        path: '/parties/suppliers/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageParties,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة الموردين',
          promptEn: 'Sign in with an authorized account to manage suppliers',
          builder: (_) => const SupplierFormScreen(),
        ),
      ),
      GoRoute(
        path: '/parties/customers/:id/edit',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageParties,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة العملاء',
          promptEn: 'Sign in with an authorized account to manage customers',
          builder: (_) => CustomerFormScreen(
            customerId: state.pathParameters['id'],
          ),
        ),
      ),
      GoRoute(
        path: '/parties/suppliers/:id/edit',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageParties,
          promptAr: 'سجّل الدخول بحساب مخوّل لإدارة الموردين',
          promptEn: 'Sign in with an authorized account to manage suppliers',
          builder: (_) => SupplierFormScreen(
            supplierId: state.pathParameters['id'],
          ),
        ),
      ),
      GoRoute(
        path: '/parties/customers/:id',
        redirect: (context, state) =>
            '/parties/details/customer/${state.pathParameters['id'] ?? ''}',
      ),
      GoRoute(
        path: '/parties/suppliers/:id',
        redirect: (context, state) =>
            '/parties/details/supplier/${state.pathParameters['id'] ?? ''}',
      ),
      GoRoute(
        path: '/cheques',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewParties,
          promptAr: 'سجّل الدخول لعرض وإدارة الشيكات',
          promptEn: 'Sign in to view and manage cheques',
          builder: (session) => ChequesScreen(
            merchantId: session.merchantId,
            branchId: session.branchId,
          ),
        ),
      ),
      GoRoute(
        path: '/parties/details/:type/:id',
        builder: (context, state) {
          final typeStr = state.pathParameters['type'] ?? 'customer';
          final partyId = state.pathParameters['id'] ?? '';
          return _StaffAccessScreen(
            capability: AppCapability.viewParties,
            promptAr: 'سجّل الدخول لعرض تفاصيل الحساب',
            promptEn: 'Sign in to view account details',
            builder: (_) => PartyDetailScreen(
              partyId: partyId,
              partyType: typeStr == 'supplier' ? PartyType.supplier : PartyType.customer,
            ),
          );
        },
      ),
      GoRoute(
        path: '/pos',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.createSale,
          promptAr: 'سجّل الدخول لفتح نقطة البيع',
          promptEn: 'Sign in to open Point of Sale',
          builder: (_) => const PosScreen(),
        ),
      ),
      GoRoute(
        path: '/sales',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewSales,
          promptAr: 'سجّل الدخول لعرض المبيعات',
          promptEn: 'Sign in to view sales',
          builder: (_) => const SalesListScreen(),
        ),
      ),
      GoRoute(
        path: '/sales/:id',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewSales,
          promptAr: 'سجّل الدخول لعرض تفاصيل الفاتورة',
          promptEn: 'Sign in to view invoice details',
          builder: (_) => SaleDetailScreen(
            saleId: state.pathParameters['id'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/purchases',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewPurchases,
          promptAr: 'سجّل الدخول لعرض المشتريات',
          promptEn: 'Sign in to view purchases',
          builder: (_) => const PurchasesListScreen(),
        ),
      ),
      GoRoute(
        path: '/purchases/new',
        builder: (context, state) {
          final prefill = state.extra is PurchasePrefillRequest
              ? state.extra as PurchasePrefillRequest
              : null;
          return _StaffAccessScreen(
            capability: AppCapability.createPurchase,
            promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل المشتريات',
            promptEn: 'Sign in with an authorized account to record purchases',
            builder: (_) => PurchaseFormScreen(prefill: prefill),
          );
        },
      ),
      GoRoute(
        path: '/purchases/:id',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewPurchases,
          promptAr: 'سجّل الدخول لعرض تفاصيل فاتورة الشراء',
          promptEn: 'Sign in to view purchase invoice details',
          builder: (_) => PurchaseDetailScreen(
            purchaseId: state.pathParameters['id'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/receipts/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.recordReceipt,
          promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل سند قبض',
          promptEn: 'Sign in with an authorized account to record a receipt voucher',
          builder: (_) => ReceiptVoucherScreen(
            initialCustomerId: state.uri.queryParameters['customerId'],
          ),
        ),
      ),
      GoRoute(
        path: '/disbursements/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.recordDisbursement,
          promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل سند صرف',
          promptEn: 'Sign in with an authorized account to record a payment voucher',
          builder: (_) => DisbursementVoucherScreen(
            initialSupplierId: state.uri.queryParameters['supplierId'],
          ),
        ),
      ),
      GoRoute(
        path: '/expenses',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewExpenses,
          promptAr: 'سجّل الدخول لعرض المصروفات',
          promptEn: 'Sign in to view expenses',
          builder: (session) {
            final authorizer = getIt<StaffAccessAuthorizer>();
            return ExpensesListScreen(
              reversalSessionId: authorizer.canAccess(
                AppCapability.reverseExpense,
                branchId: session.branchId,
              )
                  ? session.id
                  : null,
            );
          },
        ),
      ),
      GoRoute(
        path: '/expenses/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.createExpense,
          promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل المصروفات',
          promptEn: 'Sign in with an authorized account to record expenses',
          builder: (_) => const ExpenseFormScreen(),
        ),
      ),
      GoRoute(
        path: '/shifts',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageShifts,
          promptAr: 'سجّل الدخول لإدارة الوردية',
          promptEn: 'Sign in to manage shifts',
          builder: (_) => const CashShiftScreen(),
        ),
      ),
      GoRoute(
        path: '/returns',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewReturns,
          promptAr: 'سجّل الدخول لعرض المرتجعات',
          promptEn: 'Sign in to view returns',
          builder: (_) => const ReturnsListScreen(),
        ),
      ),
      GoRoute(
        path: '/returns/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.createReturn,
          promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل المرتجعات',
          promptEn: 'Sign in with an authorized account to record returns',
          builder: (_) => ReturnFormScreen(
            saleId: state.uri.queryParameters['saleId'],
            purchaseId: state.uri.queryParameters['purchaseId'],
          ),
        ),
      ),
      GoRoute(
        path: '/exchanges/new',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.createExchange,
          promptAr: 'سجّل الدخول بحساب مخوّل لتسجيل الاستبدال',
          promptEn: 'Sign in with an authorized account to record exchanges',
          builder: (_) => ExchangeScreen(saleId: state.uri.queryParameters['saleId']),
        ),
      ),
      GoRoute(
        path: '/staff',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageStaff,
          promptAr: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة',
          promptEn: 'Sign in with the owner account to open this page',
          builder: (session) => BlocProvider<StaffManagementCubit>(
            create: (_) => getIt<StaffManagementCubit>()
              ..loadStaff(
                merchantId: session.merchantId,
                branchId: session.branchId,
              ),
            child: StaffManagementScreen(
              merchantId: session.merchantId,
              branchId: session.branchId,
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/staff/policies',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.managePolicies,
          promptAr: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة',
          promptEn: 'Sign in with the owner account to open this page',
          builder: (session) => BlocProvider<PolicySettingsCubit>(
            create: (_) => getIt<PolicySettingsCubit>(),
            child: PolicySettingsScreen(merchantId: session.merchantId),
          ),
        ),
      ),
      GoRoute(
        path: '/staff/audit',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewAuditLogs,
          promptAr: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة',
          promptEn: 'Sign in with the owner account to open this page',
          builder: (session) => BlocProvider<ApprovalAuditCubit>(
            create: (_) => getIt<ApprovalAuditCubit>()
              ..loadLogs(
                merchantId: session.merchantId,
                branchId: session.branchId,
              ),
            child: ApprovalAuditScreen(
              merchantId: session.merchantId,
              branchId: session.branchId,
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/reports',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewReports,
          promptAr: 'سجّل الدخول بحساب مخوّل لعرض التقارير',
          promptEn: 'Sign in with an authorized account to view reports',
          builder: (_) => const ReportsDashboardScreen(),
        ),
      ),
      GoRoute(
        path: '/backup',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageBackupRestore,
          promptAr: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة',
          promptEn: 'Sign in with the owner account to open this page',
          builder: (_) => const BackupRecoveryScreen(),
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.manageSettings,
          promptAr: 'سجّل الدخول بحساب المالك لتعديل إعدادات النشاط',
          promptEn: 'Sign in with the owner account to edit business settings',
          builder: (_) => const MerchantSettingsScreen(),
        ),
      ),
      GoRoute(
        path: '/help',
        builder: (context, state) => _StaffAccessScreen(
          capability: AppCapability.viewHome,
          promptAr: 'سجّل الدخول لعرض دليل الاستخدام',
          promptEn: 'Sign in to view user guide',
          builder: (_) => const UserGuideScreen(),
        ),
      ),
      GoRoute(
        path: '/owner',
        builder: (context, state) => _ownerAccess(
          (session, isOwnerOnly) => _ownerShell(session, 0, isOwnerOnly),
        ),
      ),
      GoRoute(
        path: '/owner/decisions',
        builder: (context, state) => _ownerAccess(
          (session, isOwnerOnly) => _ownerShell(session, 1, isOwnerOnly),
        ),
      ),
      GoRoute(
        path: '/owner/branches',
        builder: (context, state) => _ownerAccess(
          (session, isOwnerOnly) => _ownerShell(session, 2, isOwnerOnly),
        ),
      ),
    ],
  );
}

GoRouter appRouter = createAppRouter();

Widget _ownerAccess(Widget Function(StaffSession, bool isOwnerOnly) builder) =>
    _StaffAccessScreen(
      capability: AppCapability.viewOwnerControl,
      promptAr: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة',
      promptEn: 'Sign in with the owner account to open this page',
      ownerBuilder: builder,
    );

Widget _ownerShell(StaffSession session, int tab, bool isOwnerOnly) =>
    OwnerShellScreen(
      key: ValueKey('${session.id}:$isOwnerOnly'),
      merchantId: session.merchantId,
      decisionBranchId: session.branchId,
      isOwnerOnlyDevice: isOwnerOnly,
      initialTab: tab,
    );

class _StaffAccessScreen extends StatefulWidget {
  const _StaffAccessScreen({
    required this.capability,
    required this.promptAr,
    required this.promptEn,
    this.builder,
    this.ownerBuilder,
  }) : assert(builder != null || ownerBuilder != null);

  final AppCapability capability;
  final String promptAr;
  final String promptEn;
  final Widget Function(StaffSession)? builder;
  final Widget Function(StaffSession, bool isOwnerOnly)? ownerBuilder;

  @override
  State<_StaffAccessScreen> createState() => _StaffAccessScreenState();
}

class _StaffAccessScreenState extends State<_StaffAccessScreen> {
  late final Future<({Device? device, bool isOwnerOnly})> _deviceScope =
      _loadDeviceScope();

  Future<({Device? device, bool isOwnerOnly})> _loadDeviceScope() async {
    final repo = getIt<ActivationRepository>();
    final device = await repo.getActiveDevice();
    final isOwnerOnly = device == null ? false : await repo.isOwnerOnlyDevice();
    return (device: device, isOwnerOnly: isOwnerOnly);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = getIt<StaffAuthCubit>();
    return FutureBuilder<({Device? device, bool isOwnerOnly})>(
      future: _deviceScope,
      builder: (context, snapshot) {
        final device = snapshot.data?.device;
        final isOwnerOnly = snapshot.data?.isOwnerOnly ?? false;
        if (!snapshot.hasError && snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return BlocBuilder<StaffAuthCubit, StaffAuthState>(
          bloc: cubit,
          builder: (context, state) {
            final auth = getIt<StaffAuthService>();
            final authorizer = getIt<StaffAccessAuthorizer>();
            final session = auth.activeSession;
            if (device != null && device.branchId != null && session != null &&
                session.deviceId == device.id && session.merchantId == device.merchantId &&
                session.branchId == device.branchId &&
                authorizer.canAccess(widget.capability, branchId: device.branchId) &&
                !state.isLocked) {
              final child = widget.ownerBuilder != null
                  ? widget.ownerBuilder!(session, isOwnerOnly)
                  : widget.builder!(session);
              return KeyedSubtree(key: ValueKey(session.id), child: child);
            }
            return _LockedOrLogin(
              key: ValueKey('${auth.activeUser?.id}:${state.isLocked}:${widget.capability.name}'),
              cubit: cubit,
              device: device,
              isOwnerOnly: isOwnerOnly,
              promptAr: widget.promptAr,
              promptEn: widget.promptEn,
              isLocked: state.isLocked,
            );
          },
        );
      },
    );
  }
}

class _LockedOrLogin extends StatefulWidget {
  const _LockedOrLogin({
    super.key,
    required this.cubit,
    required this.device,
    required this.isOwnerOnly,
    required this.promptAr,
    required this.promptEn,
    required this.isLocked,
  });

  final StaffAuthCubit cubit;
  final Device? device;
  final bool isOwnerOnly;
  final String promptAr;
  final String promptEn;
  final bool isLocked;

  @override
  State<_LockedOrLogin> createState() => _LockedOrLoginState();
}

class _LockedOrLoginState extends State<_LockedOrLogin> {
  late final Future<({bool revoked, bool mustChangePin})> _status =
      _loadUserStatus();

  Future<({bool revoked, bool mustChangePin})> _loadUserStatus() async {
    final user = getIt<StaffAuthService>().activeUser;
    if (user == null) return (revoked: false, mustChangePin: false);
    final db = getIt<AppDatabase>();
    final row = await (db.select(db.users)
          ..where((table) => table.id.equals(user.id)))
        .getSingleOrNull();
    if (row == null) return (revoked: false, mustChangePin: false);
    return (
      revoked: !row.isActive || row.disabledAt != null,
      mustChangePin: row.mustChangePin,
    );
  }

  Future<void> _switchUser() async {
    final device = widget.device;
    if (device == null || device.branchId == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: widget.cubit,
        child: StaffSwitchDialog(
          merchantId: device.merchantId,
          branchId: device.branchId,
        ),
      ),
    );
  }

  AppBar _buildAppBar(BuildContext context, String title) {
    final canPop = Navigator.of(context).canPop();
    return AppBar(
      title: Text(title),
      leading: canPop || widget.isOwnerOnly
          ? null
          : BackButton(
              key: const Key('locked-return-home-back'),
              onPressed: () => context.go('/home'),
            ),
    );
  }

  Widget _returnHomeButton(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('locked-return-home-button'),
      onPressed: () => context.go('/home'),
      icon: const Icon(AppIcons.home, size: 18),
      label: Text(context.l10n.backToHome),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final showReturnHome = !Navigator.of(context).canPop() && !widget.isOwnerOnly;
    return FutureBuilder<({bool revoked, bool mustChangePin})>(
      future: _status,
      builder: (context, snapshot) {
        final revoked = widget.isLocked && (snapshot.data?.revoked ?? false);
        final mustChangePin = snapshot.data?.mustChangePin ?? false;
        if (revoked) {
          return Scaffold(
            appBar: _buildAppBar(context, strings.signIn),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.block, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      StaffAccessAuthorizer.localizedRevokedStaffMessage(
                        strings.isEnglish,
                      ),
                      key: const Key('revoked-session-message'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: widget.cubit.lockSession,
                          child: Text(strings.lockSession),
                        ),
                        OutlinedButton(
                          onPressed: widget.device == null
                              ? null
                              : _switchUser,
                          child: Text(strings.switchUser),
                        ),
                        if (showReturnHome) _returnHomeButton(context),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (mustChangePin) {
          return Scaffold(
            appBar: _buildAppBar(
              context,
              strings.tr('تغيير رمز PIN', 'Change PIN'),
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.password, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      StaffAccessAuthorizer.localizedMustChangePinMessage(
                        strings.isEnglish,
                      ),
                      key: const Key('must-change-pin-message'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: widget.device == null || widget.device!.branchId == null
                              ? null
                              : _switchUser,
                          child: Text(
                            strings.tr(
                              'تبديل المستخدم وتغيير الرمز',
                              'Switch User & Change PIN',
                            ),
                          ),
                        ),
                        if (showReturnHome) _returnHomeButton(context),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final activeUser = getIt<StaffAuthService>().activeUser;
        final deniedWhileSignedIn = !widget.isLocked && activeUser != null;
        return Scaffold(
          appBar: _buildAppBar(context, strings.signIn),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (deniedWhileSignedIn) ...[
                    const Icon(Icons.lock_outline, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      StaffAccessAuthorizer.localizedAccessDeniedMessage(
                        strings.isEnglish,
                      ),
                      key: const Key('access-denied-message'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    strings.tr(widget.promptAr, widget.promptEn),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: widget.device == null || widget.device!.branchId == null
                            ? null
                            : _switchUser,
                        child: Text(
                          deniedWhileSignedIn
                              ? strings.switchUser
                              : strings.signIn,
                        ),
                      ),
                      if (showReturnHome) _returnHomeButton(context),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

void resetAppRouter({String initialLocation = '/'}) {
  appRouter = createAppRouter(initialLocation: initialLocation);
}
