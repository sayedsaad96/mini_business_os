import '../../features/owner/presentation/widgets/opportunities_view.dart';
import '../../features/commercial/presentation/commercial_tools.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/di/injection.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../../core/motion/motion.dart';
import '../../core/ui/app_card.dart';
import '../../core/ui/kpi_card.dart';
import '../../core/ui/loading_view.dart';
import '../../core/ui/section_header.dart';
import '../../core/ui/status_pill.dart';
import '../../features/activation/domain/models/business_preset.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../../features/activation/presentation/widgets/subscription_monitor.dart';
import '../../features/auth/domain/models/app_capability.dart';
import '../../features/auth/domain/services/staff_access_authorizer.dart';
import '../../features/auth/domain/services/staff_auth_service.dart';
import '../../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../../features/auth/presentation/cubit/staff_auth_state.dart';
import '../../features/auth/presentation/dialogs/staff_switch_dialog.dart';
import '../../features/auth/presentation/widgets/active_staff_badge.dart';
import '../../core/time/business_time_zone.dart';
import '../../features/manufacturing/domain/repositories/mrp_repository.dart';
import '../../features/manufacturing/domain/repositories/work_order_repository.dart';
import '../../features/reports/domain/repositories/report_repository.dart';
import '../../features/settings/domain/repositories/settings_repository.dart';
import '../../features/shifts/domain/models/cash_shift.dart';
import '../../features/shifts/domain/repositories/shift_repository.dart';
import '../../features/sync/presentation/cubit/sync_cubit.dart';
import '../../features/sync/presentation/widgets/sync_status_badge.dart';
import '../../features/owner/presentation/widgets/app_mode_switcher.dart';
import '../../features/sync/presentation/widgets/operator_messages_banner.dart';
import '../app_router.dart';
import '../app_strings.dart';
import '../locale_cubit.dart';
import '../theme_cubit.dart';
import '../widgets/home_core_actions.dart';
import '../widgets/home_operations_directory.dart';
import '../widgets/home_shift_status_bar.dart';

/// Merchant operational home: today's pulse, the five core actions and the
/// operations catalog. Data loads once per visit (pull to refresh).
class MerchantHomeScreen extends StatefulWidget {
  const MerchantHomeScreen({super.key});

  @override
  State<MerchantHomeScreen> createState() => _MerchantHomeScreenState();
}

class _MerchantHomeScreenState extends State<MerchantHomeScreen>
    with RouteAware {
  Merchant? _merchant;
  Branch? _branch;
  CashShift? _activeShift;
  DateTime? _lastLoadedAt;
  Map<String, Money>? _pulse;
  _AttentionData? _attention;
  _ManufacturingHomeSummary? _mfgSummary;
  bool _pulseLoading = true;
  bool _canViewReportsPulse = false;
  bool _manufacturingEnabled = false;
  bool _multiWarehouseEnabled = false;
  bool _isSidebarVisible = true;
  ModalRoute<void>? _subscribedRoute;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appRouteObserver.subscribe(this, route);
      }
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    super.dispose();
  }

  @override
  void didPopNext() {
    _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    final generation = ++_loadGeneration;
    if (mounted && (!silent || _pulse == null)) {
      setState(() => _pulseLoading = true);
    }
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
    if (!mounted || generation != _loadGeneration) return;
    final isFactoryPreset =
        merchant != null &&
        merchant.businessPreset == BusinessPreset.factoryOperations.code;
    var manufacturingEnabled = isFactoryPreset;
    var multiWarehouseEnabled = isFactoryPreset;
    if (merchant != null && getIt.isRegistered<SettingsRepository>()) {
      try {
        final settings = await getIt<SettingsRepository>().getSettings(
          merchant.id,
          branchId: branch?.id,
        );
        manufacturingEnabled = isFactoryPreset || settings.manufacturingEnabled;
        multiWarehouseEnabled = settings.multiWarehouseEnabled;
      } catch (_) {}
    }

    final canViewReports = branch != null &&
        getIt<StaffAccessAuthorizer>().canAccess(
          AppCapability.viewReports,
          branchId: branch.id,
        );
    final canViewMfg = branch != null &&
        getIt<StaffAccessAuthorizer>().canAccess(
          AppCapability.viewManufacturing,
          branchId: branch.id,
        );
    setState(() {
      _merchant = merchant;
      _branch = branch;
      _canViewReportsPulse = canViewReports;
      _manufacturingEnabled = manufacturingEnabled;
      _multiWarehouseEnabled = multiWarehouseEnabled;
    });

    CashShift? activeShift;
    if (branch != null && getIt.isRegistered<ShiftRepository>()) {
      try {
        activeShift = await getIt<ShiftRepository>().getActiveShift(branch.id);
      } catch (_) {
        activeShift = null;
      }
    }

    final mfgSummary = (manufacturingEnabled && canViewMfg)
        ? await _loadManufacturingSummary(merchant, branch)
        : null;
    final pulse = canViewReports ? await _loadPulseData(merchant, branch) : null;
    final attention = canViewReports
        ? await _loadAttention(
            merchant,
            branch,
            materialShortageCount: mfgSummary?.shortageMaterialCount ?? 0,
          )
        : null;
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _activeShift = activeShift;
      _pulse = pulse;
      _attention = attention;
      _mfgSummary = mfgSummary;
      _lastLoadedAt = DateTime.now();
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
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final isDesktop = width >= 800;
    final useCompactRail = isDesktop && (width < 1000 || textScale > 1.3);
    final useCompactFab = width < 360 || textScale > 1.3;

    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;
    bool allowed(AppCapability capability) =>
        !unlocked || authorizer.canAccess(capability, branchId: _branch?.id);

    final merchant = _merchant;
    final branch = _branch;
    final titleText = merchant?.businessName ?? 'Mini Business OS';
    final subtitleText = branch?.name ?? strings.defaultBranchSubtitle;

    Widget themeToggle() => IconButton(
      tooltip: strings.toggleThemeTooltip,
      onPressed: () => context.read<ThemeCubit>().toggle(),
      icon: AnimatedSwitcher(
        duration: disableAnimations ? Duration.zero : AppDurations.base,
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
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('language-toggle-button'),
                borderRadius: AppRadius.pill,
                onTap: () => getIt<LocaleCubit>().toggle(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.cardBackground,
                    borderRadius: AppRadius.pill,
                    border: Border.all(color: semantic.cardBorder),
                  ),
                  child: Text(
                    strings.languageToggleLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: semantic.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    final mainScrollView = RefreshIndicator(
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(isDesktop ? AppSpacing.xl : AppSpacing.lg),
        child: Align(
          alignment: AlignmentDirectional.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OperatorMessagesBanner(),
                const SubscriptionNotice(),
                if (branch != null)
                  HomeShiftStatusBar(
                    activeShift: _activeShift,
                    isLoading: _pulseLoading && _lastLoadedAt == null,
                    lastRefreshedAt: _lastLoadedAt,
                    canManageShifts: allowed(AppCapability.manageShifts),
                    onManageShift: () => context.push('/shifts'),
                  ),
                SectionHeader(title: strings.ownerPulseHeading),
                _buildPulseCards(isDesktop, strings),
                const SizedBox(height: AppSpacing.xl),
                RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(title: strings.coreActionsHeading),
                      HomeCoreActions(
                        canCreateSale: allowed(AppCapability.createSale),
                        canRecordReceipt: allowed(AppCapability.recordReceipt),
                        canCreatePurchase: allowed(
                          AppCapability.createPurchase,
                        ),
                        canRecordDisbursement: allowed(
                          AppCapability.recordDisbursement,
                        ),
                        canCreateExpense: allowed(AppCapability.createExpense),
                        onSell: () => context.push('/pos'),
                        onCollect: () => context.push('/receipts/new'),
                        onBuy: () => context.push('/purchases/new'),
                        onPay: () => context.push('/disbursements/new'),
                        onSpend: () => context.push('/expenses/new'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                _AttentionCard(
                  signals: _attention,
                  restricted: !_canViewReportsPulse,
                  isLoading: _pulseLoading,
                  onRetry: _load,
                  strings: strings,
                ),
                if (_manufacturingEnabled &&
                    allowed(AppCapability.viewManufacturing)) ...[
                  const SizedBox(height: AppSpacing.md),
                  _buildManufacturingPulseStrip(
                    context,
                    strings,
                    canManage: allowed(AppCapability.manageManufacturing),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                const CommercialTools(),
                const OwnerTools(),
                const SizedBox(height: AppSpacing.xl),
                RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(title: strings.catalogHeading),
                      HomeOperationsDirectory(
                        entries: _authorizedEntries(strings),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final scaffold = Builder(
      builder: (sheetOpenerContext) => Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: isDesktop
              ? IconButton(
                  key: const Key('desktop-sidebar-toggle'),
                  tooltip: _isSidebarVisible
                      ? strings.hideSidebarTooltip
                      : strings.showSidebarTooltip,
                  onPressed: () =>
                      setState(() => _isSidebarVisible = !_isSidebarVisible),
                  icon: AnimatedSwitcher(
                    duration: disableAnimations
                        ? Duration.zero
                        : AppDurations.fast,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: Icon(
                      key: ValueKey(_isSidebarVisible),
                      _isSidebarVisible ? AppIcons.menuOpen : AppIcons.menu,
                      size: 20,
                    ),
                  ),
                )
              : null,
          title: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: dark
                        ? const [Color(0xFF2DD4A0), Color(0xFF0A7A5A)]
                        : const [Color(0xFF0A7A5A), Color(0xFF065F46)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  AppIcons.store,
                  size: 18,
                  color: dark ? const Color(0xFF052E22) : Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                      ),
                    ),
                    Text(
                      subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(60),
          actions: [
            if (textScale <= 1.3) languageToggle(),
            if ((!isDesktop && width >= 360) || width >= 960)
              IconButton(
                key: const Key('home-user-guide-button'),
                tooltip: strings.tr('دليل الاستخدام', 'User Guide'),
                icon: const Icon(AppIcons.help, size: 20),
                onPressed: () => context.push('/help'),
              ),
            themeToggle(),
            if (isDesktop && textScale <= 1.3) ...[
              if (merchant != null) ...[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width >= 1100 ? 280 : 230,
                  ),
                  child: ActiveStaffBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (merchant != null) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: SyncStatusBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (width >= 1180)
                Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 10,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.successContainer,
                    borderRadius: AppRadius.pill,
                    border: Border.all(
                      color: semantic.success.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: semantic.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        strings.branchLocalConnected,
                        style: TextStyle(
                          color: semantic.successOnContainer,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 4, end: 12),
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
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.lg,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            strings.storeActionsTooltip,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: semantic.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (merchant != null)
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                ActiveStaffBadge(
                                  merchantId: merchant.id,
                                  branchId: branch?.id,
                                ),
                                if (getIt.isRegistered<SyncCubit>())
                                  SyncStatusBadge(
                                    merchantId: merchant.id,
                                    branchId: branch?.id,
                                    cubit: sheetOpenerContext.read<SyncCubit>(),
                                  ),
                              ],
                            ),
                          const SizedBox(height: AppSpacing.md),
                          AppModeSwitcher(
                            isOwnerMode: false,
                            onToggle: () {
                              Navigator.pop(sheetContext);
                              context.go('/owner');
                            },
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          const Divider(),
                          const SizedBox(height: AppSpacing.xs),
                          _SheetMenuTile(
                            icon: dark ? AppIcons.lightMode : AppIcons.darkMode,
                            title: dark ? strings.lightMode : strings.darkMode,
                            onTap: () => context.read<ThemeCubit>().toggle(),
                          ),
                          if (getIt.isRegistered<LocaleCubit>())
                            _SheetMenuTile(
                              icon: Icons.language,
                              title: strings.switchLanguageMenu,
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
                  _buildCollapsibleDesktopSidebar(
                    context,
                    strings,
                    compact: useCompactRail,
                  ),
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
      final auth = getIt<StaffAuthService>();
      final isLocked = auth.isLocked || auth.activeSession == null;
      final merchant = _merchant;
      final branch = _branch;
      if (isLocked && merchant != null && branch != null) {
        final semantic = AppSemanticColors.of(context);
        return AppCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    AppIcons.lock,
                    size: 20,
                    color: semantic.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      strings.signInForPulse,
                      style: TextStyle(color: semantic.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                key: const Key('home-sign-in-button'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => BlocProvider.value(
                    value: getIt<StaffAuthCubit>(),
                    child: StaffSwitchDialog(
                      merchantId: merchant.id,
                      branchId: branch.id,
                    ),
                  ),
                ),
                icon: const Icon(AppIcons.login, size: 18),
                label: Text(
                  strings.signInButtonLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      }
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
      bool emphasized = false,
    }) {
      return StaggeredEntrance(
        index: index,
        child: KpiCard(
          label: label,
          value: strings.formatMoney(money),
          numericValue: money.majorUnits,
          valueFormatter: (t) =>
              strings.formatMoney(Money.fromMajor(t, currency: money.currency)),
          icon: icon,
          accentTone: tone,
          emphasized: emphasized,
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
        emphasized: true,
      ),
      moneyCard(
        index: 1,
        label: strings.todayCollections,
        money: pulse['collections']!,
        icon: AppIcons.wallet,
        tone: AppTone.info,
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
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final columns = isDesktop && textScale <= 1.3
            ? 4
            : (constraints.maxWidth >= 340 && textScale <= 1.3 ? 2 : 1);
        const gap = 12.0;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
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

  Future<_ManufacturingHomeSummary?> _loadManufacturingSummary(
    Merchant? merchant,
    Branch? branch,
  ) async {
    if (merchant == null || branch == null) return null;
    try {
      final currency = Currency.fromCode(merchant.currency);
      var inProgressCount = 0;
      var draftCount = 0;
      var wipMinor = 0;
      if (getIt.isRegistered<WorkOrderRepository>()) {
        final orders = await getIt<WorkOrderRepository>().getWorkOrders(
          merchantId: merchant.id,
          branchId: branch.id,
        );
        for (final o in orders) {
          if (o.isInProgress) {
            inProgressCount++;
            wipMinor += o.materialCost.minorUnits + o.overheadCost.minorUnits;
          } else if (o.isDraft) {
            draftCount++;
          }
        }
      }
      var shortageCount = 0;
      if (getIt.isRegistered<MrpRepository>()) {
        final plan = await getIt<MrpRepository>().calculateRequirements(
          merchantId: merchant.id,
          branchId: branch.id,
        );
        shortageCount = plan.shortageItems.length;
      }
      return _ManufacturingHomeSummary(
        inProgressCount: inProgressCount,
        draftCount: draftCount,
        shortageMaterialCount: shortageCount,
        wipValue: Money(wipMinor, currency: currency),
      );
    } catch (_) {
      return null;
    }
  }

  Widget _buildManufacturingPulseStrip(
    BuildContext context,
    AppStrings strings, {
    required bool canManage,
  }) {
    final semantic = AppSemanticColors.of(context);
    final summary = _mfgSummary;
    final currency = Currency.fromCode(_merchant?.currency ?? 'EGP');
    final wipValue = summary?.wipValue ?? Money.zero(currency: currency);
    final shortageCount = summary?.shortageMaterialCount ?? 0;

    return AppCard(
      key: const Key('home-manufacturing-strip'),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.products, size: 18, color: semantic.info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.tr('التصنيع والإنتاج', 'Manufacturing & Production'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusPill(
                label: strings.tr(
                  'قيد التشغيل: ${summary?.inProgressCount ?? 0}',
                  'In progress: ${summary?.inProgressCount ?? 0}',
                ),
                tone: AppTone.info,
              ),
              StatusPill(
                label: strings.tr(
                  'مسودة: ${summary?.draftCount ?? 0}',
                  'Draft: ${summary?.draftCount ?? 0}',
                ),
                tone: AppTone.neutral,
              ),
              StatusPill(
                label: strings.tr(
                  'تحت التشغيل (WIP): ${strings.formatMoney(wipValue)}',
                  'WIP: ${strings.formatMoney(wipValue)}',
                ),
                tone: AppTone.success,
              ),
              StatusPill(
                label: strings.tr(
                  'عجز خامات: $shortageCount',
                  'Shortages: $shortageCount',
                ),
                tone: shortageCount > 0 ? AppTone.danger : AppTone.success,
                showDot: shortageCount > 0,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push('/manufacturing/orders'),
                icon: const Icon(AppIcons.products, size: 16),
                label: Text(strings.tr('أوامر التشغيل', 'Work Orders')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/manufacturing/mrp'),
                icon: const Icon(AppIcons.reports, size: 16),
                label: Text(
                  strings.tr('تخطيط الخامات (MRP)', 'Material Planning (MRP)'),
                ),
              ),
              if (canManage)
                FilledButton.icon(
                  onPressed: () => context.push('/manufacturing/orders/new'),
                  icon: const Icon(AppIcons.add, size: 16),
                  label: Text(
                    strings.tr('أمر تشغيل جديد', 'New Work Order'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<_AttentionData?> _loadAttention(
    Merchant? merchant,
    Branch? branch, {
    int materialShortageCount = 0,
  }) async {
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
      return _AttentionData(
        outOfStockCount: inventory.outOfStockCount,
        lowStockCount: inventory.lowStockCount,
        overdueAmount: overdue,
        materialShortageCount: materialShortageCount,
      );
    } catch (_) {
      return null;
    }
  }
  // ---------- Operations catalog ----------

  List<HomeNavEntry> _authorizedEntries(AppStrings strings) {
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final unlocked = !auth.isLocked && auth.activeSession != null;

    final allEntries = [
      HomeNavEntry(
        title: strings.catProducts,
        sidebarLabel: strings.sideProducts,
        subtitle: strings.catProductsSub,
        route: '/products',
        capability: AppCapability.viewProducts,
        icon: AppIcons.products,
        tone: AppTone.success,
      ),
      HomeNavEntry(
        title: strings.catInventory,
        sidebarLabel: strings.sideInventory,
        subtitle: strings.catInventorySub,
        route: '/inventory',
        capability: AppCapability.viewInventory,
        icon: AppIcons.inventory,
        tone: AppTone.info,
      ),
      if (_multiWarehouseEnabled)
        HomeNavEntry(
          title: strings.tr('المخازن والتحويلات', 'Warehouses & Transfers'),
          sidebarLabel: strings.tr('المخازن', 'Warehouses'),
          subtitle: strings.tr(
            'إدارة المخازن والتحويلات الداخلية',
            'Manage warehouses and internal transfers',
          ),
          route: '/inventory/warehouses',
          capability: AppCapability.viewInventory,
          icon: AppIcons.inventory,
          tone: AppTone.info,
        ),
      if (_manufacturingEnabled) ...[
        HomeNavEntry(
          title: strings.tr('أوامر التشغيل', 'Work Orders'),
          sidebarLabel: strings.tr('أوامر التشغيل', 'Work Orders'),
          subtitle: strings.tr(
            'متابعة التصنيع وتكلفة الإنتاج',
            'Track manufacturing and production costing',
          ),
          route: '/manufacturing/orders',
          capability: AppCapability.viewManufacturing,
          icon: AppIcons.products,
          tone: AppTone.info,
        ),
        HomeNavEntry(
          title: strings.tr('الوصفات (BOM)', 'Recipes (BOM)'),
          sidebarLabel: strings.tr('الوصفات (BOM)', 'Recipes (BOM)'),
          subtitle: strings.tr(
            'قوائم الخامات والتكلفة المعيارية',
            'Bill of materials and standard cost',
          ),
          route: '/manufacturing/boms',
          capability: AppCapability.viewManufacturing,
          icon: AppIcons.calculate,
          tone: AppTone.success,
        ),
        HomeNavEntry(
          title: strings.tr('تخطيط الخامات (MRP)', 'Material Planning (MRP)'),
          sidebarLabel: strings.tr('تخطيط الخامات', 'MRP'),
          subtitle: strings.tr(
            'نواقص الخامات والربط بالمشتريات',
            'Material shortages and purchase planning',
          ),
          route: '/manufacturing/mrp',
          capability: AppCapability.viewManufacturing,
          icon: AppIcons.reports,
          tone: AppTone.warning,
        ),
      ],
      HomeNavEntry(
        title: strings.catParties,
        sidebarLabel: strings.sideParties,
        subtitle: strings.catPartiesSub,
        route: '/parties',
        capability: AppCapability.viewParties,
        icon: AppIcons.customers,
        tone: AppTone.warning,
      ),
      HomeNavEntry(
        title: strings.catPurchases,
        sidebarLabel: strings.sidePurchases,
        subtitle: strings.catPurchasesSub,
        route: '/purchases',
        capability: AppCapability.viewPurchases,
        icon: AppIcons.cheques,
        tone: AppTone.info,
      ),
      HomeNavEntry(
        title: strings.catExpenses,
        sidebarLabel: strings.sideExpenses,
        subtitle: strings.catExpensesSub,
        route: '/expenses',
        capability: AppCapability.viewExpenses,
        icon: AppIcons.expenses,
        tone: AppTone.danger,
      ),
      HomeNavEntry(
        title: strings.catShifts,
        sidebarLabel: strings.sideShifts,
        subtitle: strings.catShiftsSub,
        route: '/shifts',
        capability: AppCapability.manageShifts,
        icon: AppIcons.shifts,
        tone: AppTone.neutral,
      ),
      HomeNavEntry(
        title: strings.catReturns,
        sidebarLabel: strings.sideReturns,
        subtitle: strings.catReturnsSub,
        route: '/returns',
        capability: AppCapability.viewReturns,
        icon: AppIcons.returns,
        tone: AppTone.danger,
      ),
      HomeNavEntry(
        title: strings.catStaff,
        sidebarLabel: strings.sideStaff,
        subtitle: strings.catStaffSub,
        route: '/staff',
        capability: AppCapability.manageStaff,
        icon: AppIcons.staff,
        tone: AppTone.neutral,
      ),
      HomeNavEntry(
        title: strings.catReports,
        sidebarLabel: strings.sideReports,
        subtitle: strings.catReportsSub,
        route: '/reports',
        capability: AppCapability.viewReports,
        icon: AppIcons.reports,
        tone: AppTone.info,
      ),
      HomeNavEntry(
        title: strings.catBackup,
        sidebarLabel: strings.sideBackup,
        subtitle: strings.catBackupSub,
        route: '/backup',
        capability: AppCapability.manageBackupRestore,
        icon: AppIcons.backup,
        tone: AppTone.success,
      ),
      HomeNavEntry(
        title: strings.catSettings,
        sidebarLabel: strings.sideSettings,
        subtitle: strings.catSettingsSub,
        route: '/settings',
        capability: AppCapability.manageSettings,
        icon: AppIcons.settings,
        tone: AppTone.neutral,
      ),
      HomeNavEntry(
        title: strings.tr('دليل الاستخدام', 'User Guide'),
        sidebarLabel: strings.tr('دليل الاستخدام', 'User Guide'),
        subtitle: strings.tr(
          'شرح عملي لكل شاشة بالصور والخطوات',
          'Visual step-by-step guide for every screen',
        ),
        route: '/help',
        capability: AppCapability.viewHome,
        icon: AppIcons.help,
        tone: AppTone.info,
      ),
    ];
    return unlocked
        ? allEntries
            .where((entry) => authorizer.canAccess(entry.capability, branchId: _branch?.id))
            .toList()
        : allEntries;
  }

  Widget _buildCollapsibleDesktopSidebar(
    BuildContext context,
    AppStrings strings, {
    required bool compact,
  }) {
    final semantic = AppSemanticColors.of(context);
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: _isSidebarVisible ? 1.0 : 0.0,
        end: _isSidebarVisible ? 1.0 : 0.0,
      ),
      duration: disableAnimations ? Duration.zero : AppDurations.base,
      curve: AppCurves.move,
      child: SizedBox(
        height: double.infinity,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDesktopSidebar(context, strings, compact: compact),
            VerticalDivider(width: 1, color: semantic.gridDivider),
          ],
        ),
      ),
      builder: (context, value, child) {
        if (value == 0.0 && !_isSidebarVisible) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: value,
            child: child,
          ),
        );
      },
    );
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

    final authorized = _authorizedEntries(strings);
    final dailyItems = [
      (icon: AppIcons.home, label: strings.navHome, route: '/home', active: true),
      if (allowed(AppCapability.createSale))
        (icon: AppIcons.pointOfSale, label: strings.catPos, route: '/pos', active: false),
      if (allowed(AppCapability.viewSales))
        (icon: AppIcons.sales, label: strings.catSales, route: '/sales', active: false),
    ];

    const managementRoutes = HomeOperationsDirectory.managementRoutes;
    final operationItems = [
      for (final entry in authorized)
        if (!managementRoutes.contains(entry.route))
          (icon: entry.icon, label: entry.sidebarLabel, route: entry.route, active: false),
    ];
    final managementItems = [
      for (final entry in authorized)
        if (managementRoutes.contains(entry.route))
          (icon: entry.icon, label: entry.sidebarLabel, route: entry.route, active: false),
    ];

    Widget buildNavItem(({IconData icon, String label, String route, bool active}) item) {
      if (compact) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 10),
          child: Tooltip(
            message: item.label,
            child: Material(
              color: item.active ? semantic.successContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: item.active ? null : () => context.push(item.route),
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Icon(
                      item.icon,
                      size: 20,
                      color: item.active ? semantic.success : semantic.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: item.active ? semantic.successContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: item.active ? null : () => context.push(item.route),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 19,
                    color: item.active
                        ? semantic.success
                        : semantic.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            item.active ? FontWeight.w700 : FontWeight.w500,
                        color: item.active
                            ? semantic.successOnContainer
                            : semantic.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget groupHeader(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: semantic.textSecondary,
            ),
          ),
        );

    final dailyLabel = strings.isEnglish ? 'Daily' : 'يومي';
    final operationsLabel = strings.isEnglish ? 'Operations' : 'العمليات';
    final managementLabel = strings.isEnglish ? 'Management' : 'الإدارة';

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Material(
        key: const Key('desktop-sidebar'),
        color: semantic.surfaceSubtle,
        child: SizedBox(
          width: compact ? 72 : 236,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            children: [
              if (dailyItems.isNotEmpty) ...[
                if (!compact) groupHeader(dailyLabel),
                for (final item in dailyItems) buildNavItem(item),
              ],
              if (operationItems.isNotEmpty) ...[
                if (!compact)
                  groupHeader(operationsLabel)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Divider(color: semantic.gridDivider),
                  ),
                for (final item in operationItems) buildNavItem(item),
              ],
              if (managementItems.isNotEmpty) ...[
                if (!compact)
                  groupHeader(managementLabel)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Divider(color: semantic.gridDivider),
                  ),
                for (final item in managementItems) buildNavItem(item),
              ],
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
          ? semantic.success
          : (onTap == null ? semantic.textFaint : semantic.textSecondary);
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: MediaQuery.of(context).disableAnimations
                      ? Duration.zero
                      : AppDurations.fast,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? semantic.successContainer
                        : Colors.transparent,
                    borderRadius: AppRadius.pill,
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? semantic.textPrimary : color,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: DecoratedBox(
        key: const Key('mobile-bottom-nav'),
        decoration: BoxDecoration(
          color: semantic.cardBackground,
          border: Border(top: BorderSide(color: semantic.gridDivider)),
          boxShadow: AppShadows.subtle(Theme.of(context).brightness),
        ),
        child: Material(
          color: Colors.transparent,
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
      (title: strings.soldTitle, sub: strings.soldSubtitle, icon: AppIcons.pointOfSale, tone: AppTone.success, route: '/pos', cap: AppCapability.createSale),
      (title: strings.boughtTitle, sub: strings.boughtSubtitle, icon: AppIcons.import, tone: AppTone.info, route: '/purchases/new', cap: AppCapability.createPurchase),
      (title: strings.collectedTitle, sub: strings.collectedSubtitle, icon: AppIcons.moneyIn, tone: AppTone.success, route: '/receipts/new', cap: AppCapability.recordReceipt),
      (title: strings.paidTitle, sub: strings.paidSubtitle, icon: AppIcons.moneyOut, tone: AppTone.warning, route: '/disbursements/new', cap: AppCapability.recordDisbursement),
      (title: strings.spentTitle, sub: strings.spentSubtitle, icon: AppIcons.expenses, tone: AppTone.danger, route: '/expenses/new', cap: AppCapability.createExpense),
    ].where((a) => allowed(a.cap)).toList();

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          children: [
            Text(
              strings.quickActionsTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final a in actions)
              _SheetMenuTile(
                icon: a.icon,
                tone: a.tone,
                title: a.title,
                subtitle: a.sub,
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
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          children: [
            Text(
              strings.navMore,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final entry in entries)
              _SheetMenuTile(
                icon: entry.icon,
                tone: entry.tone,
                title: entry.title,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  context.push(entry.route);
                },
              ),
            if (getIt.isRegistered<LocaleCubit>()) ...[
              const SizedBox(height: AppSpacing.xs),
              const Divider(),
              const SizedBox(height: AppSpacing.xs),
              _SheetMenuTile(
                icon: Icons.language,
                title: strings.switchLanguageMenu,
                onTap: () {
                  getIt<LocaleCubit>().toggle();
                  Navigator.pop(sheetCtx);
                },
              ),
            ],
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
}

class _SheetMenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final AppTone tone;
  final VoidCallback onTap;

  const _SheetMenuTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.tone = AppTone.neutral,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = tone.resolveColors(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: container,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: subtitle != null
            ? Text(subtitle!, style: const TextStyle(fontSize: 12))
            : null,
        trailing: Icon(AppIcons.chevronForward, size: 15, color: AppSemanticColors.of(context).textFaint),
        onTap: onTap,
      ),
    );
  }
}

class _ManufacturingHomeSummary {
  final int inProgressCount;
  final int draftCount;
  final int shortageMaterialCount;
  final Money wipValue;

  const _ManufacturingHomeSummary({
    required this.inProgressCount,
    required this.draftCount,
    required this.shortageMaterialCount,
    required this.wipValue,
  });
}

class _AttentionData {
  final int outOfStockCount;
  final int lowStockCount;
  final Money overdueAmount;
  final int materialShortageCount;

  const _AttentionData({
    required this.outOfStockCount,
    required this.lowStockCount,
    required this.overdueAmount,
    this.materialShortageCount = 0,
  });

  List<String> formatSignals(AppStrings strings) => [
    if (outOfStockCount > 0)
      strings.tr(
        '$outOfStockCount صنف نفد من المخزون',
        '$outOfStockCount out of stock',
      ),
    if (lowStockCount > 0)
      strings.tr(
        '$lowStockCount صنف تحت حد الطلب',
        '$lowStockCount low stock',
      ),
    if (overdueAmount.isPositive)
      strings.tr(
        'مستحقات متأخرة: ${strings.formatMoney(overdueAmount)}',
        'Overdue receivables: ${strings.formatMoney(overdueAmount)}',
      ),
    if (materialShortageCount > 0)
      strings.tr(
        '$materialShortageCount خامات بها عجز لأوامر التشغيل',
        '$materialShortageCount materials short for work orders',
      ),
  ];
}

/// Decision-inbox summary strip: amber highlight when exceptions exist,
/// calm soft emerald-neutral treatment when everything is clear.
class _AttentionCard extends StatelessWidget {
  final _AttentionData? signals;
  final bool restricted;
  final bool isLoading;
  final VoidCallback? onRetry;
  final AppStrings strings;
  const _AttentionCard({
    required this.signals,
    required this.strings,
    this.restricted = false,
    this.isLoading = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final formattedSignals = signals?.formatSignals(strings);
    final pendingLoad = !restricted && isLoading && formattedSignals == null;
    final loadFailed = !restricted && !isLoading && formattedSignals == null;
    final isClear =
        !restricted && formattedSignals != null && formattedSignals.isEmpty;
    final tone = pendingLoad
        ? AppTone.neutral
        : (isClear ? AppTone.success : AppTone.warning);
    final (accent, container) = tone.resolveColors(context);

    return AppCard(
      padding: EdgeInsets.zero,
      borderColor: accent.withValues(alpha: 0.22),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadiusDirectional.horizontal(
                  start: Radius.circular(AppRadius.lg),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: container,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: pendingLoad
                          ? Padding(
                              padding: const EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accent,
                              ),
                            )
                          : Icon(
                              isClear ? AppIcons.success : AppIcons.info,
                              color: accent,
                              size: 20,
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            strings.decisionInboxTitle,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: semantic.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            restricted
                                ? strings.attentionRestricted
                                : pendingLoad
                                ? strings.tr(
                                    'جاري تحميل تنبيهات المخزون والمستحقات...',
                                    'Loading stock and receivable alerts...',
                                  )
                                : (loadFailed || formattedSignals == null)
                                ? strings.attentionLoadFailed
                                : formattedSignals.isEmpty
                                ? strings.attentionEmpty
                                : formattedSignals.join(' • '),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: semantic.textSecondary,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (loadFailed && onRetry != null)
                      TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(AppIcons.refresh, size: 16),
                        label: Text(strings.tr('إعادة', 'Retry')),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
