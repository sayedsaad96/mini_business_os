import 'package:material_ui/material_ui.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../core/config/activation_mode.dart';
import '../core/database/app_database.dart';
import '../core/database/migrations/database_migration_exception.dart';
import '../core/database/invoice_price_revision.dart';
import '../core/di/injection.dart';
import '../features/activation/domain/repositories/activation_repository.dart';
import '../features/activation/presentation/screens/activation_screen.dart';
import '../features/products/presentation/screens/products_list_screen.dart';
import '../features/products/presentation/screens/product_form_screen.dart';
import '../features/inventory/presentation/screens/inventory_screen.dart';
import '../features/parties/domain/models/party_transaction.dart';
import '../features/parties/presentation/screens/parties_list_screen.dart';
import '../features/parties/presentation/screens/customer_form_screen.dart';
import '../features/parties/presentation/screens/supplier_form_screen.dart';
import '../features/parties/presentation/screens/party_detail_screen.dart';
import '../features/sales/presentation/screens/pos_screen.dart';
import '../features/sales/presentation/screens/sales_list_screen.dart';
import '../features/sales/presentation/screens/sale_detail_screen.dart';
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
import '../features/auth/presentation/widgets/active_staff_badge.dart';
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../features/auth/presentation/cubit/staff_auth_state.dart';
import '../features/auth/presentation/dialogs/staff_switch_dialog.dart';
import '../features/auth/domain/services/staff_auth_service.dart';
import '../features/auth/domain/models/staff_session.dart';
import '../features/auth/domain/models/user_role.dart';
import '../features/parties/domain/repositories/party_repository.dart';
import '../features/reports/presentation/screens/reports_dashboard_screen.dart';
import '../features/backup/presentation/screens/backup_recovery_screen.dart';
import '../features/sync/presentation/cubit/sync_cubit.dart';
import '../features/sync/presentation/widgets/sync_status_badge.dart';
import '../features/owner/presentation/widgets/owner_shell_screen.dart';
import '../features/owner/presentation/widgets/app_mode_switcher.dart';
import '../core/money/money.dart';
import 'app_theme.dart';
import 'database_recovery_screen.dart';

GoRouter createAppRouter({
  String initialLocation = '/',
  ActivationMode activationMode = buildActivationMode,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      if (buildActivationMode.allowsDemo && activationMode.allowsDemo) return null;
      final location = state.uri.path;
      return location == '/activation' ? null : '/activation';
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
        path: '/home',
        builder: (context, state) => const MerchantHomeScreen(),
      ),
      GoRoute(
        path: '/products',
        builder: (context, state) => const ProductsListScreen(),
      ),
      GoRoute(
        path: '/products/new',
        builder: (context, state) => const ProductFormScreen(),
      ),
      GoRoute(
        path: '/inventory',
        builder: (context, state) => const InventoryScreen(),
      ),
      GoRoute(
        path: '/parties',
        builder: (context, state) => const PartiesListScreen(),
      ),
      GoRoute(
        path: '/parties/customers/new',
        builder: (context, state) => const CustomerFormScreen(),
      ),
      GoRoute(
        path: '/parties/suppliers/new',
        builder: (context, state) => const SupplierFormScreen(),
      ),
      GoRoute(
        path: '/parties/details/:type/:id',
        builder: (context, state) {
          final typeStr = state.pathParameters['type'] ?? 'customer';
          final partyId = state.pathParameters['id'] ?? '';
          return PartyDetailScreen(
            partyId: partyId,
            partyType: typeStr == 'supplier' ? PartyType.supplier : PartyType.customer,
          );
        },
      ),
      GoRoute(
        path: '/pos',
        builder: (context, state) => _StaffAccessScreen(
          roles: const {UserRole.owner, UserRole.manager, UserRole.cashier},
          prompt: 'سجّل الدخول لفتح نقطة البيع',
          builder: (_) => const PosScreen(),
        ),
      ),
      GoRoute(
        path: '/sales',
        builder: (context, state) => const SalesListScreen(),
      ),
      GoRoute(
        path: '/sales/:id',
        builder: (context, state) => SaleDetailScreen(
          saleId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/purchases',
        builder: (context, state) => const PurchasesListScreen(),
      ),
      GoRoute(
        path: '/purchases/new',
        builder: (context, state) => const PurchaseFormScreen(),
      ),
      GoRoute(
        path: '/purchases/:id',
        builder: (context, state) => PurchaseDetailScreen(
          purchaseId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/receipts/new',
        builder: (context, state) => ReceiptVoucherScreen(
          initialCustomerId: state.uri.queryParameters['customerId'],
        ),
      ),
      GoRoute(
        path: '/disbursements/new',
        builder: (context, state) => DisbursementVoucherScreen(
          initialSupplierId: state.uri.queryParameters['supplierId'],
        ),
      ),
      GoRoute(
        path: '/expenses',
        builder: (context, state) => BlocBuilder<StaffAuthCubit, StaffAuthState>(
          bloc: getIt<StaffAuthCubit>(),
          builder: (context, authState) {
            final auth = getIt<StaffAuthService>();
            return ExpensesListScreen(
              reversalSessionId: !authState.isLocked && auth.activeUser?.isOwner == true
                  ? auth.activeSession?.id : null,
            );
          },
        ),
      ),
      GoRoute(
        path: '/expenses/new',
        builder: (context, state) => _StaffAccessScreen(
          roles: const {UserRole.owner, UserRole.manager, UserRole.cashier, UserRole.accountant},
          prompt: 'سجّل الدخول بحساب مخوّل لتسجيل المصروفات',
          builder: (_) => const ExpenseFormScreen(),
        ),
      ),
      GoRoute(
        path: '/shifts',
        builder: (context, state) => _StaffAccessScreen(
          roles: const {UserRole.owner, UserRole.manager, UserRole.cashier, UserRole.accountant},
          prompt: 'سجّل الدخول لإدارة الوردية',
          builder: (_) => const CashShiftScreen(),
        ),
      ),
      GoRoute(
        path: '/returns',
        builder: (context, state) => const ReturnsListScreen(),
      ),
      GoRoute(
        path: '/returns/new',
        builder: (context, state) => _StaffAccessScreen(
          roles: const {UserRole.owner, UserRole.manager, UserRole.cashier, UserRole.accountant},
          prompt: 'سجّل الدخول بحساب مخوّل لتسجيل المرتجعات',
          builder: (_) => ReturnFormScreen(
            saleId: state.uri.queryParameters['saleId'],
            purchaseId: state.uri.queryParameters['purchaseId'],
          ),
        ),
      ),
      GoRoute(
        path: '/exchanges/new',
        builder: (context, state) => _StaffAccessScreen(
          roles: const {UserRole.owner, UserRole.manager, UserRole.cashier},
          prompt: 'سجّل الدخول بحساب مخوّل لتسجيل الاستبدال',
          builder: (_) => ExchangeScreen(saleId: state.uri.queryParameters['saleId']),
        ),
      ),
      GoRoute(
        path: '/staff',
        builder: (context, state) => _ownerAccess((session) => StaffManagementScreen(
          merchantId: session.merchantId, branchId: session.branchId,
        )),
      ),
      GoRoute(
        path: '/staff/policies',
        builder: (context, state) => _ownerAccess((session) => PolicySettingsScreen(merchantId: session.merchantId)),
      ),
      GoRoute(
        path: '/staff/audit',
        builder: (context, state) => _ownerAccess((session) => ApprovalAuditScreen(
          merchantId: session.merchantId, branchId: session.branchId,
        )),
      ),
      GoRoute(
        path: '/reports',
        builder: (context, state) => const ReportsDashboardScreen(),
      ),
      GoRoute(
        path: '/backup',
        builder: (context, state) => _ownerAccess((_) => const BackupRecoveryScreen()),
      ),
      GoRoute(
        path: '/owner',
        builder: (context, state) => _ownerAccess((session) => _ownerShell(session, 0)),
      ),
      GoRoute(
        path: '/owner/decisions',
        builder: (context, state) => _ownerAccess((session) => _ownerShell(session, 1)),
      ),
      GoRoute(
        path: '/owner/branches',
        builder: (context, state) => _ownerAccess((session) => _ownerShell(session, 2)),
      ),
    ],
  );
}

GoRouter appRouter = createAppRouter();

Widget _ownerAccess(Widget Function(StaffSession) builder) => _StaffAccessScreen(
  roles: const {UserRole.owner}, prompt: 'سجّل الدخول بحساب المالك لفتح هذه الصفحة', builder: builder,
);

Widget _ownerShell(StaffSession session, int tab) => OwnerShellScreen(
  key: ValueKey(session.id),
  merchantId: session.merchantId,
  decisionBranchId: session.branchId,
  initialTab: tab,
);

class _StaffAccessScreen extends StatefulWidget {
  const _StaffAccessScreen({required this.roles, required this.prompt, required this.builder});

  final Set<UserRole> roles;
  final String prompt;
  final Widget Function(StaffSession) builder;

  @override
  State<_StaffAccessScreen> createState() => _StaffAccessScreenState();
}

class _StaffAccessScreenState extends State<_StaffAccessScreen> {
  late final _device = getIt<ActivationRepository>().getActiveDevice();

  @override
  Widget build(BuildContext context) {
    final cubit = getIt<StaffAuthCubit>();
    return FutureBuilder<Device?>(
      future: _device,
      builder: (context, snapshot) {
        final device = snapshot.data;
        if (!snapshot.hasError && snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return BlocBuilder<StaffAuthCubit, StaffAuthState>(
          bloc: cubit,
          builder: (context, state) {
            final auth = getIt<StaffAuthService>();
            final session = auth.activeSession;
            if (device != null && device.branchId != null && session != null &&
                session.deviceId == device.id && session.merchantId == device.merchantId &&
                session.branchId == device.branchId && widget.roles.contains(auth.activeUser?.role) && !state.isLocked) {
              return KeyedSubtree(key: ValueKey(session.id), child: widget.builder(session));
            }
            return Scaffold(
              appBar: AppBar(title: const Text('تسجيل الدخول')),
              body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.prompt, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: device == null || device.branchId == null ? null : () => showDialog<void>(
                    context: context,
                    builder: (_) => BlocProvider.value(value: cubit, child: StaffSwitchDialog(
                      merchantId: device.merchantId, branchId: device.branchId,
                    )),
                  ),
                  child: const Text('تسجيل الدخول'),
                ),
              ])),
            );
          },
        );
      },
    );
  }
}

void resetAppRouter({String initialLocation = '/'}) {
  appRouter = createAppRouter(initialLocation: initialLocation);
}

/// Splash / Bootstrap screen to determine activation state
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  DatabaseMigrationException? _migrationFailure;

  @override
  void initState() {
    super.initState();
    _checkInitialState();
  }

  Future<void> _checkInitialState() async {
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;

    try {
      final isActivated = await getIt<ActivationRepository>().isDeviceActivated();
      if (mounted) {
        context.go(isActivated ? '/home' : '/activation');
      }
    } on DatabaseMigrationException catch (error) {
      if (mounted) setState(() => _migrationFailure = error);
    } catch (_) {
      if (mounted) context.go('/activation');
    }
  }

  @override
  Widget build(BuildContext context) {
    final failure = _migrationFailure;
    if (failure != null) return DatabaseRecoveryScreen(failure: failure);

    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.storefront_rounded, size: 64, color: AppTheme.slatePrimary),
            SizedBox(height: 16),
            Text(
              'Mini Business OS',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
            ),
            SizedBox(height: 8),
            Text('نظام التشغيل التجاري الخفيف', style: TextStyle(color: AppTheme.slateSecondary)),
            SizedBox(height: 24),
            CircularProgressIndicator(strokeWidth: 2.5),
          ],
        ),
      ),
    );
  }
}

/// Merchant Operational Home Shell with Arabic-first UI and the 5 Core Business Actions
class MerchantHomeScreen extends StatelessWidget {
  const MerchantHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        getIt<ActivationRepository>().getActiveMerchant(),
        getIt<ActivationRepository>().getActiveBranch(),
      ]),
      builder: (context, snapshot) {
        final merchant = snapshot.hasData ? snapshot.data![0] as Merchant? : null;
        final branch = snapshot.hasData ? snapshot.data![1] as Branch? : null;

        final titleText = merchant != null ? merchant.businessName : 'Mini Business OS';
        final subtitleText = branch != null ? branch.name : 'الفرع التشغيلي';

        final scaffold = Builder(builder: (context) => Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(titleText, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(subtitleText, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.white70)),
              ],
            ),
            toolbarHeight: MediaQuery.textScalerOf(context).scale(56),
            actions: [
              if (isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3) ...[
                if (merchant != null) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: ActiveStaffBadge(merchantId: merchant.id, branchId: branch?.id)),
                if (merchant != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 132),
                    child: SyncStatusBadge(merchantId: merchant.id, branchId: branch?.id),
                  ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle, color: Color(0xFF34D399), size: 10),
                    SizedBox(width: 6),
                    Text('الفرع متصل • محلي', style: TextStyle(color: Colors.white, fontSize: 12)),
                  ]),
                ),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: AppModeSwitcher(isOwnerMode: false)),
              ] else
                IconButton(
                  tooltip: 'إجراءات المتجر',
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (sheetContext) => SafeArea(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (merchant != null) Align(alignment: AlignmentDirectional.centerStart,
                                child: ActiveStaffBadge(merchantId: merchant.id, branchId: branch?.id)),
                              if (merchant != null && getIt.isRegistered<SyncCubit>())
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: SyncStatusBadge(
                                    merchantId: merchant.id,
                                    branchId: branch?.id,
                                    cubit: context.read<SyncCubit>(),
                                  ),
                                ),
                              Container(color: AppTheme.slatePrimary,
                                child: Align(alignment: AlignmentDirectional.centerStart,
                                  child: AppModeSwitcher(isOwnerMode: false, onToggle: () { Navigator.pop(sheetContext); context.go('/owner'); }))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Owner Pulse / Today Snapshot Header
              const Text(
                'نبض النشاط اليوم (Owner Pulse)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
              ),
              const SizedBox(height: 12),
              _buildPulseCards(isDesktop, merchant?.id, branch?.id),
              const SizedBox(height: 24),

              // The 5 Core Actions: بعت، اشتريت، قبضت، دفعت، صرفت
              const Text(
                'العمليات الأساسية',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
              ),
              const SizedBox(height: 12),
              _buildCoreActionButtons(context, isDesktop),
              // Catalog & Inventory Section
              const Text(
                'إدارة العمليات والأنشطة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
              ),
              const SizedBox(height: 12),
              _buildCatalogAndInventoryCards(context, isDesktop),
              const SizedBox(height: 24),

              // Decision / Attention items placeholder
              _buildAttentionCard(),
            ],
          ),
        ),
      ),
    ));
        if (merchant == null || !getIt.isRegistered<SyncCubit>()) return scaffold;
        return BlocProvider<SyncCubit>(
          key: ValueKey((merchant.id, branch?.id)),
          create: (_) => getIt<SyncCubit>(param1: merchant.id, param2: branch?.id),
          child: scaffold,
        );
  },
);
  }

  Widget _buildCatalogAndInventoryCards(BuildContext context, bool isDesktop) {
    final cards = [
      InkWell(
        onTap: () => context.push('/products'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.emeraldLight,
                radius: 24,
                child: Icon(Icons.inventory_2_rounded, color: AppTheme.emeraldAction, size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('المنتجات والأصناف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('إدارة الكتالوج، الباركود، وحدات التعبئة والأسعار', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/inventory'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFE0F2FE),
                radius: 24,
                child: Icon(Icons.warehouse_rounded, color: Color(0xFF0284C7), size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('المخزون وسجل الحركات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('متابعة الأرصدة، جرد الأصناف، التسويات وتسجيل التوالف', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/parties'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFFEF3C7),
                radius: 24,
                child: Icon(Icons.people_alt_rounded, color: Color(0xFFD97706), size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('العملاء والموردين والحسابات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('إدارة ديون العملاء، مستحقات الموردين، الخزائن، وسندات القبض والدفع', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/purchases'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFE0F2FE),
                radius: 24,
                child: Icon(Icons.receipt_long_rounded, color: Color(0xFF0284C7), size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('سجل فواتير المشتريات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('متابعة فواتير التوريد، تسويات الدفع، ومستحقات الموردين الآجلة', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/expenses'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.roseLight,
                radius: 24,
                child: Icon(Icons.receipt_long_outlined, color: AppTheme.roseDanger, size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('سجل المصروفات التشغيلية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('متابعة الإيجار، المرتبات، الفواتير ومصروفات التشغيل اليومية', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/shifts'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFF1F5F9),
                radius: 24,
                child: Icon(Icons.point_of_sale_rounded, color: AppTheme.slatePrimary, size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('إدارة الخزينة والوردية (Shifts)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('فتح وغلق الورديات، جرد النقدية بالدرج، وحساب العجز والزيادة', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/returns'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFFEF2F2),
                radius: 24,
                child: Icon(Icons.assignment_return_rounded, color: AppTheme.roseDanger, size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('المرتجعات والاستبدال', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('سجل مرتجعات المبيعات والمشتريات، الاستبدال، وفواتير الـ Void', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/staff'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFEFF6FF),
                radius: 24,
                child: Icon(Icons.security_rounded, color: AppTheme.slatePrimary, size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('فريق العمل والصلاحيات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('إدارة الموظفين، رموز PIN، حدود الخصم وسجل تدقيق الموافقات', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/reports'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFEEF2FF),
                radius: 24,
                child: Icon(Icons.analytics_rounded, color: Color(0xFF4F46E5), size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التقارير والإحصائيات واليومية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('تقرير Z لليومية، الأرباح والخسائر، تقييم المخزون، أعمار الديون وتصدير Excel', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
      InkWell(
        onTap: () => context.push('/backup'),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFECFDF5),
                radius: 24,
                child: Icon(Icons.shield_outlined, color: Color(0xFF059669), size: 26),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('النسخ الاحتياطي وحماية البيانات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 2),
                    Text('تصدير واستيراد البيانات، فحص البصمة الرقمية، واستعادة النظام بأمان', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios, size: 16, color: AppTheme.slateSecondary),
            ],
          ),
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 900 ? 3 : (constraints.maxWidth >= 600 ? 2 : 1);
        final itemWidth = crossAxisCount == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - (crossAxisCount - 1) * 10) / crossAxisCount;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: cards.map((c) => SizedBox(width: itemWidth, child: c)).toList(),
        );
      },
    );
  }

  Future<Map<String, Money>> _loadPulseData(String? merchantId, String? branchId) async {
    if (merchantId == null) {
      return {
        'sales': const Money(0),
        'collections': const Money(0),
        'receivables': const Money(0),
        'payables': const Money(0),
      };
    }

    try {
      final db = getIt<AppDatabase>();
      final partyRepo = getIt<PartyRepository>();

      final now = DateTime.now();
      final startOfDay = DateTime(now.year, now.month, now.day);
      final endOfDay = DateTime(now.year, now.month, now.day, 23, 59, 59);

      // Today's Sales
      final salesQuery = db.selectOnly(db.sales)
        ..where(db.sales.merchantId.equals(merchantId) &
            db.sales.createdAt.isBiggerOrEqualValue(startOfDay) &
            db.sales.createdAt.isSmallerOrEqualValue(endOfDay));
      final salesSum = db.sales.totalAmount.sum();
      salesQuery.addColumns([salesSum]);
      final salesRow = await salesQuery.getSingle();
      final saleCredits = await salePriceCreditsInRange(
        db,
        merchantId: merchantId,
        start: startOfDay,
        end: DateTime(now.year, now.month, now.day + 1),
      );
      final salesTotal = Money((salesRow.read(salesSum) ?? 0) - saleCredits);

      // Today's Collections (payments from sales + customer collection party transactions)
      final paymentsQuery = db.selectOnly(db.payments)
        ..where(db.payments.merchantId.equals(merchantId) &
            db.payments.createdAt.isBiggerOrEqualValue(startOfDay) &
            db.payments.createdAt.isSmallerOrEqualValue(endOfDay));
      final paymentsSum = db.payments.amount.sum();
      paymentsQuery.addColumns([paymentsSum]);
      final paymentsRow = await paymentsQuery.getSingle();
      final paymentsTotal = paymentsRow.read(paymentsSum) ?? 0;

      final collectionsQuery = db.selectOnly(db.partyTransactions)
        ..where(db.partyTransactions.merchantId.equals(merchantId) &
            db.partyTransactions.partyType.equals('customer') &
            db.partyTransactions.transactionType.equals('payment_collection') &
            db.partyTransactions.createdAt.isBiggerOrEqualValue(startOfDay) &
            db.partyTransactions.createdAt.isSmallerOrEqualValue(endOfDay));
      final collectionsSum = db.partyTransactions.amount.sum();
      collectionsQuery.addColumns([collectionsSum]);
      final collectionsRow = await collectionsQuery.getSingle();
      final partyCollectionsTotal = collectionsRow.read(collectionsSum) ?? 0;

      final totalCollections = Money(paymentsTotal + partyCollectionsTotal);

      // Total Receivables & Payables
      final receivables = await partyRepo.getTotalReceivables(merchantId: merchantId);
      final payables = await partyRepo.getTotalPayables(merchantId: merchantId);

      return {
        'sales': salesTotal,
        'collections': totalCollections,
        'receivables': receivables,
        'payables': payables,
      };
    } catch (_) {
      return {
        'sales': const Money(0),
        'collections': const Money(0),
        'receivables': const Money(0),
        'payables': const Money(0),
      };
    }
  }

  Widget _buildPulseCards(bool isDesktop, String? merchantId, String? branchId) {
    return FutureBuilder<Map<String, Money>>(
      future: _loadPulseData(merchantId, branchId),
      builder: (context, snapshot) {
        final data = snapshot.data ?? {
          'sales': const Money(0),
          'collections': const Money(0),
          'receivables': const Money(0),
          'payables': const Money(0),
        };

        final cards = [
          _PulseItem(
            title: 'مبيعات اليوم',
            value: data['sales']!.formatArabic(),
            icon: Icons.point_of_sale,
            color: AppTheme.emeraldAction,
          ),
          _PulseItem(
            title: 'المقبوض اليوم',
            value: data['collections']!.formatArabic(),
            icon: Icons.savings_outlined,
            color: AppTheme.emeraldAction,
          ),
          _PulseItem(
            title: 'ليا عند العملاء',
            value: data['receivables']!.formatArabic(),
            icon: Icons.account_balance_wallet,
            color: AppTheme.amberWarning,
          ),
          _PulseItem(
            title: 'عليا للموردين',
            value: data['payables']!.formatArabic(),
            icon: Icons.local_shipping_outlined,
            color: AppTheme.roseDanger,
          ),
        ];

        return LayoutBuilder(builder: (context, constraints) {
          final columns = isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3 ? 4 : (constraints.maxWidth >= 600 ? 2 : 1);
          final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
          return Wrap(spacing: 8, runSpacing: 8,
            children: cards.map((card) => SizedBox(width: width, child: card)).toList());
        });
      },
    );
  }

  Widget _buildCoreActionButtons(BuildContext context, bool isDesktop) {
    final actions = [
      _ActionButton(
        title: 'بعت',
        subtitle: 'تسجيل بيع جديد',
        icon: Icons.shopping_cart_checkout,
        color: AppTheme.emeraldAction,
        onTap: () => context.push('/pos'),
      ),
      _ActionButton(
        title: 'اشتريت',
        subtitle: 'فاتورة مشتريات',
        icon: Icons.add_shopping_cart,
        color: const Color(0xFF0284C7),
        onTap: () => context.push('/purchases/new'),
      ),
      _ActionButton(
        title: 'قبضت',
        subtitle: 'تحصيل من عميل',
        icon: Icons.arrow_downward_rounded,
        color: const Color(0xFF0D9488),
        onTap: () => context.push('/receipts/new'),
      ),
      _ActionButton(
        title: 'دفعت',
        subtitle: 'سداد لمورد',
        icon: Icons.arrow_upward_rounded,
        color: AppTheme.amberWarning,
        onTap: () => context.push('/disbursements/new'),
      ),
      _ActionButton(
        title: 'صرفت',
        subtitle: 'تسجيل مصروف',
        icon: Icons.receipt_long,
        color: AppTheme.roseDanger,
        onTap: () => context.push('/expenses/new'),
      ),
    ];

    if (isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3) {
      return Row(
        children: actions.map((a) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: a))).toList(),
      );
    } else {
      return Column(
        children: actions.map((a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: a)).toList(),
      );
    }
  }

  Widget _buildAttentionCard() {
    return Card(
      color: AppTheme.amberLight,
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: AppTheme.amberWarning, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مركز القرارات (Decision Inbox)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF92400E)),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'لا توجد استثناءات أو موافقات معلقة حالياً. جاهز لبدء العمليات التشغيلية.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF78350F)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PulseItem extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _PulseItem({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap ??
            () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('عملية "$title" — سيتم تفعيلها في المراحل القادمة'),
                  duration: const Duration(seconds: 1),
                ),
              );
            },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.slateSecondary.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}
