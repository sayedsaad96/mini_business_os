import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/di/injection.dart';
import '../../core/money/money.dart';
import '../../core/motion/motion.dart';
import '../../core/ui/app_card.dart';
import '../../core/ui/kpi_card.dart';
import '../../core/ui/loading_view.dart';
import '../../core/ui/section_header.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../../features/auth/domain/models/app_capability.dart';
import '../../features/auth/domain/services/staff_access_authorizer.dart';
import '../../features/auth/domain/services/staff_auth_service.dart';
import '../../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../../features/auth/presentation/cubit/staff_auth_state.dart';
import '../../features/auth/presentation/widgets/active_staff_badge.dart';
import '../../core/time/business_time_zone.dart';
import '../../features/reports/domain/repositories/report_repository.dart';
import '../../features/sync/presentation/cubit/sync_cubit.dart';
import '../../features/sync/presentation/widgets/sync_status_badge.dart';
import '../../features/owner/presentation/widgets/app_mode_switcher.dart';
import '../app_strings.dart';
import '../locale_cubit.dart';
import '../theme_cubit.dart';

/// Merchant operational home: today's pulse, the five core actions and the
/// operations catalog. Data loads once per visit (pull to refresh).
class MerchantHomeScreen extends StatefulWidget {
  const MerchantHomeScreen({super.key});

  @override
  State<MerchantHomeScreen> createState() => _MerchantHomeScreenState();
}

class _MerchantHomeScreenState extends State<MerchantHomeScreen> {
  Merchant? _merchant;
  Branch? _branch;
  Map<String, Money>? _pulse;
  List<String>? _attention;
  bool _pulseLoading = true;
  bool _canViewReportsPulse = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _pulseLoading = true);
    Merchant? merchant;
    Branch? branch;
    try {
      final results = await Future.wait([
        getIt<ActivationRepository>().getActiveMerchant(),
        getIt<ActivationRepository>().getActiveBranch(),
      ]);
      merchant = results[0] as Merchant?;
      branch = results[1] as Branch?;
    } catch (_) {
      // Home still renders with generic identity when lookup fails.
    }
    if (!mounted) return;
    final canViewReports = branch != null &&
        getIt<StaffAccessAuthorizer>().canAccess(
          AppCapability.viewReports,
          branchId: branch.id,
        );
    setState(() {
      _merchant = merchant;
      _branch = branch;
      _canViewReportsPulse = canViewReports;
    });

    final pulse = canViewReports ? await _loadPulseData(merchant, branch) : null;
    final attention = canViewReports ? await _loadAttention(merchant, branch) : null;
    if (!mounted) return;
    setState(() {
      _pulse = pulse;
      _attention = attention;
      _pulseLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = AppStrings.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.of(context).size.width;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final isDesktop = width >= 800;
    final useCompactRail = isDesktop && (width < 1000 || textScale > 1.3);
    final useCompactFab = width < 360 || textScale > 1.3;

    final merchant = _merchant;
    final branch = _branch;
    final titleText = merchant?.businessName ?? 'Mini Business OS';
    final subtitleText = branch?.name ?? strings.defaultBranchSubtitle;

    Widget themeToggle() => IconButton(
      tooltip: strings.toggleThemeTooltip,
      onPressed: () => context.read<ThemeCubit>().toggle(),
      icon: AnimatedSwitcher(
        duration: AppDurations.base,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Icon(
          key: ValueKey(dark),
          dark ? AppIcons.lightMode : AppIcons.darkMode,
          size: 20,
        ),
      ),
    );

    Widget languageToggle() => getIt.isRegistered<LocaleCubit>()
        ? TextButton(
            key: const Key('language-toggle-button'),
            onPressed: () => getIt<LocaleCubit>().toggle(),
            child: Text(
              strings.languageToggleLabel,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          )
        : const SizedBox.shrink();

    final mainScrollView = RefreshIndicator(
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: strings.ownerPulseHeading),
            _buildPulseCards(isDesktop, strings),
            const SizedBox(height: AppSpacing.xl),
            RepaintBoundary(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: strings.coreActionsHeading),
                  _buildCoreActionButtons(context, isDesktop, strings),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            RepaintBoundary(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: strings.catalogHeading),
                  _buildCatalogAndInventoryCards(context, strings),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            _AttentionCard(
              signals: _attention,
              restricted: !_canViewReportsPulse,
              strings: strings,
            ),
          ],
        ),
      ),
    );

    final scaffold = Builder(
      builder: (sheetOpenerContext) => Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                titleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              Text(
                subtitleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: semantic.textSecondary),
              ),
            ],
          ),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(56),
          actions: [
            if (textScale <= 1.3) languageToggle(),
            themeToggle(),
            if (isDesktop && textScale <= 1.3) ...[
              if (merchant != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: ActiveStaffBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
              if (merchant != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: SyncStatusBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
              if (width >= 1100)
                Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.success, color: semantic.success, size: 12),
                      const SizedBox(width: 6),
                      Text(
                        strings.branchLocalConnected,
                        style: TextStyle(
                          color: semantic.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: AppModeSwitcher(isOwnerMode: false),
              ),
            ] else
              IconButton(
                tooltip: strings.storeActionsTooltip,
                icon: const Icon(AppIcons.more),
                onPressed: () => showModalBottomSheet<void>(
                  context: sheetOpenerContext,
                  isScrollControlled: true,
                  builder: (sheetContext) => SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (merchant != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: ActiveStaffBadge(
                                merchantId: merchant.id,
                                branchId: branch?.id,
                              ),
                            ),
                          if (merchant != null &&
                              getIt.isRegistered<SyncCubit>())
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: SyncStatusBadge(
                                merchantId: merchant.id,
                                branchId: branch?.id,
                                cubit: sheetOpenerContext.read<SyncCubit>(),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.sm),
                          AppModeSwitcher(
                            isOwnerMode: false,
                            onToggle: () {
                              Navigator.pop(sheetContext);
                              context.go('/owner');
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              dark ? AppIcons.lightMode : AppIcons.darkMode,
                            ),
                            title: Text(
                              dark ? strings.lightMode : strings.darkMode,
                            ),
                            onTap: () => context.read<ThemeCubit>().toggle(),
                          ),
                          if (getIt.isRegistered<LocaleCubit>())
                            ListTile(
                              leading: const Icon(Icons.language),
                              title: Text(strings.switchLanguageMenu),
                              onTap: () {
                                getIt<LocaleCubit>().toggle();
                                Navigator.pop(sheetContext);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: isDesktop
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildDesktopSidebar(context, strings, compact: useCompactRail),
                  const VerticalDivider(width: 1),
                  Expanded(child: mainScrollView),
                ],
              )
            : mainScrollView,
        floatingActionButton: isDesktop
            ? null
            : useCompactFab
            ? FloatingActionButton(
                key: const Key('quick-action-fab'),
                tooltip: strings.quickActionFab,
                onPressed: () => _showQuickActionsSheet(sheetOpenerContext, strings),
                child: const Icon(AppIcons.add),
              )
            : FloatingActionButton.extended(
                key: const Key('quick-action-fab'),
                onPressed: () => _showQuickActionsSheet(sheetOpenerContext, strings),
                icon: const Icon(AppIcons.add),
                label: Text(strings.quickActionFab),
              ),
        bottomNavigationBar: isDesktop
            ? null
            : _buildMobileBottomNav(sheetOpenerContext, strings),
      ),
    );

    final withAuthListener = BlocListener<StaffAuthCubit, StaffAuthState>(
      bloc: getIt<StaffAuthCubit>(),
      listener: (_, _) => _load(),
      child: scaffold,
    );

    if (merchant == null || !getIt.isRegistered<SyncCubit>()) {
      return withAuthListener;
    }
    return BlocProvider<SyncCubit>(
      key: ValueKey((merchant.id, branch?.id)),
      create: (_) => getIt<SyncCubit>(param1: merchant.id, param2: branch?.id),
      child: withAuthListener,
    );
  }

  // ---------- Pulse (today snapshot) ----------

  Widget _buildPulseCards(bool isDesktop, AppStrings strings) {
    if (!_canViewReportsPulse) {
      return Text(strings.signInForPulse);
    }
    final pulse = _pulse;
    if (pulse == null) {
      return _pulseLoading
          ? const LoadingView(items: 4, gridStyle: true)
          : Text(strings.pulseLoadFailed);
    }

    Widget moneyCard({
      required int index,
      required String label,
      required Money money,
      required IconData icon,
      required AppTone tone,
    }) {
      return StaggeredEntrance(
        index: index,
        child: KpiCard(
          label: label,
          value: money.formatArabic(),
          numericValue: money.majorUnits,
          valueFormatter: (t) => Money.fromMajor(t).formatArabic(),
          icon: icon,
          accentTone: tone,
        ),
      );
    }

    final cards = [
      moneyCard(
        index: 0,
        label: strings.todaySales,
        money: pulse['sales']!,
        icon: AppIcons.pointOfSale,
        tone: AppTone.success,
      ),
      moneyCard(
        index: 1,
        label: strings.todayCollections,
        money: pulse['collections']!,
        icon: AppIcons.wallet,
        tone: AppTone.success,
      ),
      moneyCard(
        index: 2,
        label: strings.customerReceivables,
        money: pulse['receivables']!,
        icon: AppIcons.debt,
        tone: AppTone.warning,
      ),
      moneyCard(
        index: 3,
        label: strings.supplierPayables,
        money: pulse['payables']!,
        icon: AppIcons.purchases,
        tone: AppTone.danger,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3
            ? 4
            : (constraints.maxWidth >= 600 ? 2 : 1);
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: cards
              .map((card) => SizedBox(width: width, child: card))
              .toList(),
        );
      },
    );
  }

  Future<Map<String, Money>?> _loadPulseData(
    Merchant? merchant,
    Branch? branch,
  ) async {
    if (merchant == null || branch == null) return null;
    try {
      final reports = getIt<ReportRepository>();
      final daily = await reports.getDailyClosingSummary(
        merchantId: merchant.id,
        branchId: branch.id,
        date: BusinessTimeZone.dateAt(DateTime.now(), branch.businessTimeZone),
      );
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      return {
        'sales': daily.netSales,
        'collections': daily.netCollections,
        'receivables': debts.totalCustomerReceivables,
        'payables': debts.totalSupplierPayables,
      };
    } catch (_) {
      return null;
    }
  }

  Future<List<String>?> _loadAttention(
    Merchant? merchant,
    Branch? branch,
  ) async {
    if (merchant == null || branch == null) return null;
    try {
      final reports = getIt<ReportRepository>();
      final inventory = await reports.getInventoryValuationReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final overdue =
          debts.receivables0To30 +
          debts.receivables31To60 +
          debts.receivables60Plus;
      return [
        if (inventory.outOfStockCount > 0)
          '${inventory.outOfStockCount} صنف نفد من المخزون',
        if (inventory.lowStockCount > 0)
          '${inventory.lowStockCount} صنف تحت حد الطلب',
        if (overdue.isPositive) 'مستحقات متأخرة: ${overdue.formatArabic()}',
      ];
    } catch (_) {
      return null;
    }
  }
  // ---------- The 5 core actions ----------

  Widget _buildCoreActionButtons(
    BuildContext context,
    bool isDesktop,
    AppStrings strings,
  ) {
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;
    bool allowed(AppCapability capability) =>
        !unlocked || authorizer.canAccess(capability, branchId: _branch?.id);

    final actions = [
      _CoreActionTile(
        index: 0,
        title: strings.soldTitle,
        subtitle: strings.soldSubtitle,
        icon: AppIcons.pointOfSale,
        tone: AppTone.success,
        enabled: allowed(AppCapability.createSale),
        onTap: () => context.push('/pos'),
      ),
      _CoreActionTile(
        index: 1,
        title: strings.boughtTitle,
        subtitle: strings.boughtSubtitle,
        icon: AppIcons.import,
        tone: AppTone.info,
        enabled: allowed(AppCapability.createPurchase),
        onTap: () => context.push('/purchases/new'),
      ),
      _CoreActionTile(
        index: 2,
        title: strings.collectedTitle,
        subtitle: strings.collectedSubtitle,
        icon: AppIcons.moneyIn,
        tone: AppTone.success,
        enabled: allowed(AppCapability.recordReceipt),
        onTap: () => context.push('/receipts/new'),
      ),
      _CoreActionTile(
        index: 3,
        title: strings.paidTitle,
        subtitle: strings.paidSubtitle,
        icon: AppIcons.moneyOut,
        tone: AppTone.warning,
        enabled: allowed(AppCapability.recordDisbursement),
        onTap: () => context.push('/disbursements/new'),
      ),
      _CoreActionTile(
        index: 4,
        title: strings.spentTitle,
        subtitle: strings.spentSubtitle,
        icon: AppIcons.expenses,
        tone: AppTone.danger,
        enabled: allowed(AppCapability.createExpense),
        onTap: () => context.push('/expenses/new'),
      ),
    ];

    if (isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3) {
      return Row(
        children: actions
            .map(
              (a) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: a,
                ),
              ),
            )
            .toList(),
      );
    }
    return Column(
      children: actions
          .map(
            (a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
          )
          .toList(),
    );
  }

  // ---------- Operations catalog ----------

  List<_NavEntry> _authorizedEntries(AppStrings strings) {
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;

    final allEntries = [
      _NavEntry(
        title: strings.catProducts,
        sidebarLabel: strings.sideProducts,
        subtitle: strings.catProductsSub,
        route: '/products',
        capability: AppCapability.viewProducts,
        icon: AppIcons.products,
        tone: AppTone.success,
      ),
      _NavEntry(
        title: strings.catInventory,
        sidebarLabel: strings.sideInventory,
        subtitle: strings.catInventorySub,
        route: '/inventory',
        capability: AppCapability.viewInventory,
        icon: AppIcons.inventory,
        tone: AppTone.info,
      ),
      _NavEntry(
        title: strings.catParties,
        sidebarLabel: strings.sideParties,
        subtitle: strings.catPartiesSub,
        route: '/parties',
        capability: AppCapability.viewParties,
        icon: AppIcons.customers,
        tone: AppTone.warning,
      ),
      _NavEntry(
        title: strings.catPurchases,
        sidebarLabel: strings.sidePurchases,
        subtitle: strings.catPurchasesSub,
        route: '/purchases',
        capability: AppCapability.viewPurchases,
        icon: AppIcons.cheques,
        tone: AppTone.info,
      ),
      _NavEntry(
        title: strings.catExpenses,
        sidebarLabel: strings.sideExpenses,
        subtitle: strings.catExpensesSub,
        route: '/expenses',
        capability: AppCapability.viewExpenses,
        icon: AppIcons.expenses,
        tone: AppTone.danger,
      ),
      _NavEntry(
        title: strings.catShifts,
        sidebarLabel: strings.sideShifts,
        subtitle: strings.catShiftsSub,
        route: '/shifts',
        capability: AppCapability.manageShifts,
        icon: AppIcons.shifts,
        tone: AppTone.neutral,
      ),
      _NavEntry(
        title: strings.catReturns,
        sidebarLabel: strings.sideReturns,
        subtitle: strings.catReturnsSub,
        route: '/returns',
        capability: AppCapability.viewReturns,
        icon: AppIcons.returns,
        tone: AppTone.danger,
      ),
      _NavEntry(
        title: strings.catStaff,
        sidebarLabel: strings.sideStaff,
        subtitle: strings.catStaffSub,
        route: '/staff',
        capability: AppCapability.manageStaff,
        icon: AppIcons.staff,
        tone: AppTone.neutral,
      ),
      _NavEntry(
        title: strings.catReports,
        sidebarLabel: strings.sideReports,
        subtitle: strings.catReportsSub,
        route: '/reports',
        capability: AppCapability.viewReports,
        icon: AppIcons.reports,
        tone: AppTone.info,
      ),
      _NavEntry(
        title: strings.catBackup,
        sidebarLabel: strings.sideBackup,
        subtitle: strings.catBackupSub,
        route: '/backup',
        capability: AppCapability.manageBackupRestore,
        icon: AppIcons.backup,
        tone: AppTone.success,
      ),
      _NavEntry(
        title: strings.catSettings,
        sidebarLabel: strings.sideSettings,
        subtitle: strings.catSettingsSub,
        route: '/settings',
        capability: AppCapability.manageSettings,
        icon: AppIcons.settings,
        tone: AppTone.neutral,
      ),
    ];
    return unlocked
        ? allEntries
            .where((entry) => authorizer.canAccess(entry.capability, branchId: _branch?.id))
            .toList()
        : allEntries;
  }

  Widget _buildDesktopSidebar(
    BuildContext context,
    AppStrings strings, {
    required bool compact,
  }) {
    final semantic = AppSemanticColors.of(context);
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;
    bool allowed(AppCapability c) =>
        !unlocked || authorizer.canAccess(c, branchId: _branch?.id);

    final items = [
      (icon: AppIcons.home, label: strings.navHome, route: '/home', active: true),
      if (allowed(AppCapability.createSale))
        (icon: AppIcons.pointOfSale, label: strings.catPos, route: '/pos', active: false),
      if (allowed(AppCapability.viewSales))
        (icon: AppIcons.sales, label: strings.catSales, route: '/sales', active: false),
      for (final entry in _authorizedEntries(strings))
        (icon: entry.icon, label: entry.sidebarLabel, route: entry.route, active: false),
    ];

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Material(
        key: const Key('desktop-sidebar'),
        color: semantic.cardBackground,
        child: SizedBox(
          width: compact ? 64 : 216,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            children: [
              for (final item in items)
                compact
                    ? IconButton(
                        tooltip: item.label,
                        icon: Icon(
                          item.icon,
                          color: item.active
                              ? Theme.of(context).colorScheme.secondary
                              : semantic.textSecondary,
                        ),
                        onPressed: item.active
                            ? null
                            : () => context.push(item.route),
                      )
                    : ListTile(
                        dense: true,
                        selected: item.active,
                        leading: Icon(item.icon, size: 20),
                        title: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        onTap: item.active
                            ? null
                            : () => context.push(item.route),
                      ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileBottomNav(BuildContext context, AppStrings strings) {
    final semantic = AppSemanticColors.of(context);
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;
    final canViewSales =
        !unlocked || authorizer.canAccess(AppCapability.viewSales, branchId: _branch?.id);
    final canViewParties =
        !unlocked || authorizer.canAccess(AppCapability.viewParties, branchId: _branch?.id);

    Widget navItem({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback? onTap,
    }) {
      final color = active
          ? Theme.of(context).colorScheme.secondary
          : (onTap == null ? semantic.textFaint : semantic.textSecondary);
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color, fontWeight: active ? FontWeight.w700 : FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Material(
        key: const Key('mobile-bottom-nav'),
        color: semantic.cardBackground,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: semantic.cardBorder)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                navItem(
                  icon: AppIcons.home,
                  label: strings.navHome,
                  active: true,
                  onTap: null,
                ),
                navItem(
                  icon: AppIcons.sales,
                  label: strings.navSales,
                  active: false,
                  onTap: canViewSales ? () => context.push('/sales') : null,
                ),
                navItem(
                  icon: AppIcons.wallet,
                  label: strings.navAccounts,
                  active: false,
                  onTap: canViewParties ? () => context.push('/parties') : null,
                ),
                navItem(
                  icon: AppIcons.more,
                  label: strings.navMore,
                  active: false,
                  onTap: () => _showMoreSheet(context, strings),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showQuickActionsSheet(BuildContext context, AppStrings strings) {
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;
    bool allowed(AppCapability c) =>
        !unlocked || authorizer.canAccess(c, branchId: _branch?.id);
    final actions = [
      (title: strings.soldTitle, sub: strings.soldSubtitle, icon: AppIcons.pointOfSale, route: '/pos', cap: AppCapability.createSale),
      (title: strings.boughtTitle, sub: strings.boughtSubtitle, icon: AppIcons.import, route: '/purchases/new', cap: AppCapability.createPurchase),
      (title: strings.collectedTitle, sub: strings.collectedSubtitle, icon: AppIcons.moneyIn, route: '/receipts/new', cap: AppCapability.recordReceipt),
      (title: strings.paidTitle, sub: strings.paidSubtitle, icon: AppIcons.moneyOut, route: '/disbursements/new', cap: AppCapability.recordDisbursement),
      (title: strings.spentTitle, sub: strings.spentSubtitle, icon: AppIcons.expenses, route: '/expenses/new', cap: AppCapability.createExpense),
    ].where((a) => allowed(a.cap)).toList();

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              strings.quickActionsTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final a in actions)
              ListTile(
                leading: Icon(a.icon),
                title: Text(a.title),
                subtitle: Text(a.sub),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  context.push(a.route);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showMoreSheet(BuildContext context, AppStrings strings) {
    final entries = _authorizedEntries(strings);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            for (final entry in entries)
              ListTile(
                leading: Icon(entry.icon),
                title: Text(entry.title),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  context.push(entry.route);
                },
              ),
            if (getIt.isRegistered<LocaleCubit>())
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(strings.switchLanguageMenu),
                onTap: () {
                  getIt<LocaleCubit>().toggle();
                  Navigator.pop(sheetCtx);
                },
              ),
            const SizedBox(height: AppSpacing.sm),
            AppModeSwitcher(
              isOwnerMode: false,
              onToggle: () {
                Navigator.pop(sheetCtx);
                context.go('/owner');
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCatalogAndInventoryCards(
    BuildContext context,
    AppStrings strings,
  ) {
    final entries = _authorizedEntries(strings);

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 900
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        final itemWidth = crossAxisCount == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - (crossAxisCount - 1) * 10) /
                  crossAxisCount;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < entries.length; i++)
              SizedBox(
                width: itemWidth,
                child: StaggeredEntrance(
                  index: i,
                  child: _NavCard(entry: entries[i]),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NavEntry {
  final String title;
  final String sidebarLabel;
  final String subtitle;
  final String route;
  final AppCapability capability;
  final IconData icon;
  final AppTone tone;

  const _NavEntry({
    required this.title,
    required this.sidebarLabel,
    required this.subtitle,
    required this.route,
    required this.capability,
    required this.icon,
    required this.tone,
  });
}

/// Card in the operations grid: tinted icon tile + title + hint + chevron.
class _NavCard extends StatelessWidget {
  final _NavEntry entry;

  const _NavCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = entry.tone.resolveColors(context);

    return AppCard(
      onTap: () => context.push(entry.route),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: container,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(entry.icon, color: accent, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: semantic.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: semantic.textSecondary,
                    height: 1.5,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(AppIcons.chevronForward, size: 16, color: semantic.textFaint),
        ],
      ),
    );
  }
}

/// One of the five core money actions; visually stronger than nav cards.
class _CoreActionTile extends StatelessWidget {
  final int index;
  final String title;
  final String subtitle;
  final IconData icon;
  final AppTone tone;
  final bool enabled;
  final VoidCallback onTap;

  const _CoreActionTile({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = tone.resolveColors(context);

    return StaggeredEntrance(
      index: index,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: AppCard(
          onTap: enabled ? onTap : null,
          borderColor: enabled
              ? accent.withValues(alpha: 0.35)
              : semantic.cardBorder,
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: accent, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                enabled ? AppIcons.chevronForward : Icons.lock_outline,
                size: 15,
                color: semantic.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Decision-inbox placeholder strip; amber tone adapts to dark mode.
class _AttentionCard extends StatelessWidget {
  final List<String>? signals;
  final bool restricted;
  final AppStrings strings;
  const _AttentionCard({
    required this.signals,
    required this.strings,
    this.restricted = false,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = AppTone.warning.resolveColors(context);
    final semantic = AppSemanticColors.of(context);

    return AppCard(
      background: container,
      borderColor: container,
      child: Row(
        children: [
          Icon(AppIcons.info, color: accent, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.decisionInboxTitle,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: semantic.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  restricted
                      ? strings.attentionRestricted
                      : signals == null
                      ? strings.attentionLoadFailed
                      : signals!.isEmpty
                      ? strings.attentionEmpty
                      : signals!.join(' • '),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: semantic.textSecondary,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
