import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../core/config/activation_mode.dart';
import '../core/database/app_database.dart';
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
import '../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../features/auth/presentation/cubit/staff_auth_state.dart';
import '../features/auth/presentation/dialogs/staff_switch_dialog.dart';
import '../features/auth/domain/services/staff_auth_service.dart';
import '../features/auth/domain/models/staff_session.dart';
import '../features/auth/domain/models/user_role.dart';
import '../features/reports/presentation/screens/reports_dashboard_screen.dart';
import '../features/backup/presentation/screens/backup_recovery_screen.dart';
import '../features/owner/presentation/widgets/owner_shell_screen.dart';
import 'screens/merchant_home_screen.dart';
import 'screens/splash_screen.dart';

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
            return _LockedOrLogin(
              key: ValueKey('${auth.activeUser?.id}:${state.isLocked}'),
              cubit: cubit,
              device: device,
              prompt: widget.prompt,
              isLocked: state.isLocked,
            );
          },
        );
      },
    );
  }
}

const _revokedSessionMessage =
    'تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، ولا يمكن تنفيذ عمليات جديدة.';

class _LockedOrLogin extends StatefulWidget {
  const _LockedOrLogin({
    super.key,
    required this.cubit,
    required this.device,
    required this.prompt,
    required this.isLocked,
  });

  final StaffAuthCubit cubit;
  final Device? device;
  final String prompt;
  final bool isLocked;

  @override
  State<_LockedOrLogin> createState() => _LockedOrLoginState();
}

class _LockedOrLoginState extends State<_LockedOrLogin> {
  late final Future<bool> _revoked = _checkRevoked();

  Future<bool> _checkRevoked() async {
    final user = getIt<StaffAuthService>().activeUser;
    if (user == null) return false;
    final db = getIt<AppDatabase>();
    final row = await (db.select(db.users)
          ..where((table) => table.id.equals(user.id)))
        .getSingleOrNull();
    return row != null && (!row.isActive || row.disabledAt != null);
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _revoked,
      builder: (context, snapshot) {
        final revoked = widget.isLocked && snapshot.data == true;
        if (revoked) {
          return Scaffold(
            appBar: AppBar(title: const Text('تسجيل الدخول')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.block, size: 48),
                    const SizedBox(height: 16),
                    const Text(
                      _revokedSessionMessage,
                      key: Key('revoked-session-message'),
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
                          child: const Text('قفل الجلسة'),
                        ),
                        OutlinedButton(
                          onPressed: widget.device == null
                              ? null
                              : _switchUser,
                          child: const Text('تبديل المستخدم'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('تسجيل الدخول')),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.prompt, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: widget.device == null || widget.device!.branchId == null
                      ? null
                      : _switchUser,
                  child: const Text('تسجيل الدخول'),
                ),
              ],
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
