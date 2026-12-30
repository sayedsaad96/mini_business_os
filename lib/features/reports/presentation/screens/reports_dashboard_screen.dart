import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_router.dart';
import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/models/user_profile.dart';
import '../../../auth/domain/repositories/staff_repository.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../parties/domain/models/customer.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/party_transaction.dart';
import '../../../parties/domain/models/supplier.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../../products/domain/models/category.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../data/services/branch_business_time_settings.dart';
import '../../data/services/report_file_export.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/manufacturing_report.dart';
import '../../domain/models/operations_activity_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/report_filter.dart';
import '../../domain/models/sales_report.dart';
import '../cubit/reports_cubit.dart';
import '../cubit/reports_state.dart';
import '../widgets/daily_closing_view.dart';
import '../widgets/debts_report_view.dart';
import '../widgets/inventory_report_view.dart';
import '../widgets/manufacturing_report_view.dart';
import '../widgets/operations_report_view.dart';
import '../widgets/profit_loss_view.dart';
import '../widgets/sales_profit_view.dart';

class ReportsDashboardScreen extends StatelessWidget {
  const ReportsDashboardScreen({super.key, this.exportDestination = const ExportDestination()});

  final ExportDestination exportDestination;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<ReportsCubit>(),
      child: _ReportsDashboardView(exportDestination),
    );
  }
}

class _ReportsDashboardView extends StatefulWidget {
  const _ReportsDashboardView(this.exportDestination);

  final ExportDestination exportDestination;

  @override
  State<_ReportsDashboardView> createState() => _ReportsDashboardViewState();
}

class _ReportsDashboardViewState extends State<_ReportsDashboardView>
    with TickerProviderStateMixin, RouteAware {
  late TabController _tabController;
  ModalRoute<void>? _subscribedRoute;
  bool _reloadingFromPush = false;
  String? _merchantId;
  String? _branchId;
  String _timeZoneId = BusinessTimeZone.defaultId;
  bool _canViewReports = false;
  bool _canViewProfit = false;
  bool _canExport = false;
  bool _manufacturingEnabled = false;
  bool _canViewManufacturing = false;
  static const _zoneLabelsAr = {
    'Africa/Cairo': 'القاهرة',
    'Asia/Riyadh': 'الرياض',
    'Asia/Dubai': 'دبي',
    'Europe/London': 'لندن',
    'America/New_York': 'نيويورك',
  };
  static const _zoneLabelsEn = {
    'Africa/Cairo': 'Cairo',
    'Asia/Riyadh': 'Riyadh',
    'Asia/Dubai': 'Dubai',
    'Europe/London': 'London',
    'America/New_York': 'New York',
  };

  List<ReportsTab> _tabs = _tabsFor(
    canViewProfit: false,
    showManufacturing: false,
  );

  static List<ReportsTab> _tabsFor({
    required bool canViewProfit,
    required bool showManufacturing,
  }) => [
    ReportsTab.dailyClosing,
    ReportsTab.sales,
    if (canViewProfit) ReportsTab.profit,
    ReportsTab.inventory,
    ReportsTab.debts,
    ReportsTab.operations,
    if (showManufacturing) ReportsTab.manufacturing,
  ];

  @override
  void initState() {
    super.initState();
    _syncAccessFlags(reloadTabs: false);
    _tabs = _tabsFor(
      canViewProfit: _canViewProfit,
      showManufacturing: _manufacturingEnabled && _canViewManufacturing,
    );
    _tabController = TabController(length: _tabs.length, vsync: this);
    _tabController.addListener(_handleTabSelection);
    _initMerchantContext();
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
  void didPopNext() {
    if (!_reloadingFromPush && mounted && _canViewReports && _merchantId != null) {
      context.read<ReportsCubit>().loadReportData(
        merchantId: _merchantId!,
        branchId: _branchId,
      );
    }
  }

  Future<void> _pushAndRefresh(String route) async {
    _reloadingFromPush = true;
    try {
      await context.push(route);
      if (mounted && _canViewReports && _merchantId != null) {
        await context.read<ReportsCubit>().loadReportData(
          merchantId: _merchantId!,
          branchId: _branchId,
        );
      }
    } finally {
      _reloadingFromPush = false;
    }
  }

  void _syncAccessFlags({bool reloadTabs = true}) {
    final authorizer = getIt<StaffAccessAuthorizer>();
    final viewReports = authorizer.canAccess(
      AppCapability.viewReports,
      branchId: _branchId,
    );
    final viewProfit = authorizer.canAccess(
      AppCapability.viewProfitReports,
      branchId: _branchId,
    );
    final exportReports = authorizer.canAccess(
      AppCapability.exportReports,
      branchId: _branchId,
    );
    final viewManufacturing = authorizer.canAccess(
      AppCapability.viewManufacturing,
      branchId: _branchId,
    );
    final nextTabs = _tabsFor(
      canViewProfit: viewProfit,
      showManufacturing: _manufacturingEnabled && viewManufacturing,
    );
    final tabsChanged = nextTabs.length != _tabs.length;
    if (reloadTabs && tabsChanged) {
      final previousTab = _tabs[_tabController.index];
      _tabController.removeListener(_handleTabSelection);
      _tabController.dispose();
      _tabs = nextTabs;
      final restoredIndex = _tabs.indexOf(previousTab);
      _tabController = TabController(
        length: _tabs.length,
        initialIndex: restoredIndex >= 0 ? restoredIndex : 0,
        vsync: this,
      );
      _tabController.addListener(_handleTabSelection);
      if (restoredIndex < 0 && mounted) {
        context.read<ReportsCubit>().selectTab(_tabs.first);
      }
    }
    _canViewReports = viewReports;
    _canViewProfit = viewProfit;
    _canExport = exportReports;
    _canViewManufacturing = viewManufacturing;
  }

  void _handleTabSelection() {
    if (_tabController.indexIsChanging) return;
    if (!_canViewReports) return;
    final selected = _tabs[_tabController.index];
    final cubit = context.read<ReportsCubit>();
    cubit.selectTab(selected);
    if (_merchantId != null) {
      cubit.loadReportData(merchantId: _merchantId!, branchId: _branchId);
    }
  }

  Future<void> _initMerchantContext() async {
    try {
      final actRepo = getIt<ActivationRepository>();
      final merchant = await actRepo.getActiveMerchant();
      final branch = await actRepo.getActiveBranch();
      var manufacturingEnabled =
          merchant?.businessPreset == BusinessPreset.factoryOperations.code;
      if (merchant != null &&
          !manufacturingEnabled &&
          getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            merchant.id,
            branchId: branch?.id,
          );
          manufacturingEnabled = settings.manufacturingEnabled;
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _merchantId = merchant?.id ?? 'm-default';
          _branchId = branch?.id;
          _timeZoneId = branch?.businessTimeZone ?? BusinessTimeZone.defaultId;
          _manufacturingEnabled = manufacturingEnabled;
          _syncAccessFlags();
        });

        context.read<ReportsCubit>().configureBranchTimeZone(_timeZoneId);
        if (_canViewReports) {
          context.read<ReportsCubit>().loadReportData(
            merchantId: _merchantId!,
            branchId: _branchId,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _merchantId = 'm-default';
          _branchId = null;
          _timeZoneId = BusinessTimeZone.defaultId;
          _syncAccessFlags();
        });
        context.read<ReportsCubit>().configureBranchTimeZone(_timeZoneId);
        if (_canViewReports) {
          context.read<ReportsCubit>().loadReportData(
            merchantId: _merchantId!,
            branchId: _branchId,
          );
        }
      }
    }
  }

  bool _isCurrentBranchOwner(StaffAuthService auth) {
    final user = auth.activeUser;
    final session = auth.activeSession;
    return !auth.isLocked &&
        user != null &&
        user.isActive &&
        user.isOwner &&
        session != null &&
        user.id == session.userId &&
        user.merchantId == _merchantId &&
        session.merchantId == _merchantId &&
        session.branchId == _branchId &&
        (user.isAllBranches || user.branchId == _branchId);
  }

  Widget _buildTimeZoneAction() {
    if (_branchId == null || !getIt.isRegistered<StaffAuthService>()) {
      return const SizedBox.shrink();
    }
    final auth = getIt<StaffAuthService>();
    return StreamBuilder<Object?>(
      stream: auth.activeUserStream,
      builder: (context, _) => StreamBuilder<bool>(
        stream: auth.lockStatusStream,
        builder: (context, _) => _isCurrentBranchOwner(auth)
            ? IconButton(
                icon: const Icon(AppIcons.shifts),
                tooltip: context.tr('المنطقة الزمنية للفرع', 'Branch Time Zone'),
                onPressed: _changeTimeZone,
              )
            : const SizedBox.shrink(),
      ),
    );
  }

  Future<void> _changeTimeZone() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var query = '';
        var choice = _timeZoneId;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final search = query.trim().toLowerCase();
            final isEnglish = context.isEnglish;
            final zoneLabels = isEnglish ? _zoneLabelsEn : _zoneLabelsAr;
            final zones = BusinessTimeZone.ids
                .where(
                  (id) =>
                      id.toLowerCase().contains(search) ||
                      (_zoneLabelsAr[id]?.contains(search) ?? false) ||
                      (_zoneLabelsEn[id]?.toLowerCase().contains(search) ?? false),
                )
                .toList();
            return AlertDialog(
              title: Text(context.tr('المنطقة الزمنية للفرع', 'Branch Time Zone')),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: context.tr('بحث عن منطقة زمنية', 'Search time zone'),
                        prefixIcon: const Icon(AppIcons.search),
                      ),
                      onChanged: (value) => setDialogState(() => query = value),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: zones.length,
                        itemBuilder: (context, index) {
                          final zone = zones[index];
                          final label = zoneLabels[zone];
                          return ListTile(
                            title: Text(
                              label ?? zone,
                              textDirection: label == null
                                  ? TextDirection.ltr
                                  : null,
                            ),
                            subtitle: label == null
                                ? null
                                : Text(zone, textDirection: TextDirection.ltr),
                            trailing: zone == choice
                                ? const Icon(AppIcons.success)
                                : null,
                            onTap: () => setDialogState(() => choice = zone),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(context.l10n.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, choice),
                  child: Text(context.l10n.save),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || selected == null || selected == _timeZoneId) return;
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null ||
        branchId == null ||
        !getIt.isRegistered<StaffAuthService>() ||
        !_isCurrentBranchOwner(getIt<StaffAuthService>())) {
      return;
    }
    try {
      await getIt<BranchBusinessTimeSettings>().save(
        merchantId: merchantId,
        branchId: branchId,
        timeZoneId: selected,
      );
      if (!mounted) return;
      setState(() => _timeZoneId = selected);
      final cubit = context.read<ReportsCubit>();
      cubit.configureBranchTimeZone(selected);
      cubit.loadReportData(merchantId: merchantId, branchId: branchId);
      showAppSnackBar(
        context,
        context.tr('تم حفظ المنطقة الزمنية للفرع', 'Branch time zone saved'),
        type: AppSnackBarType.success,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تعذر حفظ المنطقة الزمنية للفرع', 'Failed to save branch time zone'),
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _handleDateFilterChange(
    ReportDateFilterType filterType,
    ReportDateRange currentRange,
  ) async {
    if (_merchantId == null) return;

    if (filterType == ReportDateFilterType.custom) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 365)),
        initialDateRange: DateTimeRange(
          start: currentRange.firstDay,
          end: currentRange.lastDay,
        ),
      );

      if (picked != null && mounted) {
        context.read<ReportsCubit>().changeDateFilter(
          ReportDateFilterType.custom,
          customStart: picked.start,
          customEnd: picked.end,
          merchantId: _merchantId!,
          branchId: _branchId,
        );
      }
    } else {
      context.read<ReportsCubit>().changeDateFilter(
        filterType,
        merchantId: _merchantId!,
        branchId: _branchId,
      );
    }
  }

  Future<void> _handleExport({required bool pdf}) async {
    try {
      await getIt<StaffAccessAuthorizer>().requireCapability(
        AppCapability.exportReports,
        merchantId: _merchantId,
        branchId: _branchId,
      );
    } on StateError catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          error.message,
          type: AppSnackBarType.error,
        );
      }
      return;
    }
    if (!mounted) return;
    final cubit = context.read<ReportsCubit>();
    final state = cubit.state;
    if (state.selectedTab == ReportsTab.profit && !_canViewProfit) {
      showAppSnackBar(
        context,
        StaffAccessAuthorizer.localizedAccessDeniedMessage(context.isEnglish),
        type: AppSnackBarType.error,
      );
      return;
    }
    final available = switch (state.selectedTab) {
      ReportsTab.dailyClosing => state.dailyClosing != null,
      ReportsTab.sales => state.salesReport != null,
      ReportsTab.profit => state.profitLossReport != null,
      ReportsTab.inventory => state.inventoryReport != null,
      ReportsTab.debts => state.debtsReport != null,
      ReportsTab.operations => state.operationsReport != null,
      ReportsTab.manufacturing => state.manufacturingReport != null,
    };
    if (state.isLoading || state.errorMessage != null || !available) {
      showAppSnackBar(
        context,
        context.tr('لا توجد بيانات متاحة للتصدير حالياً', 'No data available to export right now'),
        type: AppSnackBarType.warning,
      );
      return;
    }
    final csv = cubit.exportCurrentReportToCsv();
    if (csv == null || csv.isEmpty) return;
    try {
      final bytes = pdf
          ? await ReportFileExport.pdfBytes(csv)
          : ReportFileExport.csvBytes(csv);
      final extension = pdf ? 'pdf' : 'csv';
      final result = await widget.exportDestination.deliver(
        name: 'report_${state.selectedTab.name}.$extension',
        mimeType: pdf ? 'application/pdf' : 'text/csv',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? context.tr('تم حفظ التقرير', 'Report saved')
            : context.tr('تم فتح المشاركة للتقرير', 'Opened share sheet for report'),
        type: AppSnackBarType.success,
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          context.tr('تعذر تصدير التقرير', 'Failed to export report'),
          type: AppSnackBarType.warning,
        );
      }
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return BlocListener<StaffAuthCubit, StaffAuthState>(
      bloc: getIt<StaffAuthCubit>(),
      listener: (context, _) {
        final hadAccess = _canViewReports;
        setState(_syncAccessFlags);
        if (_canViewReports && !hadAccess && _merchantId != null) {
          context.read<ReportsCubit>().loadReportData(
            merchantId: _merchantId!,
            branchId: _branchId,
          );
        } else if (_canViewReports && _merchantId != null) {
          context.read<ReportsCubit>().loadReportData(
            merchantId: _merchantId!,
            branchId: _branchId,
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: AppIcons.reports,
            title: context.tr('التقارير والتحليلات واليومية', 'Reports & Analytics'),
            tone: AppTone.info,
          ),
          actions: [
            _buildTimeZoneAction(),
            if (_canExport)
              PopupMenuButton<bool>(
                key: const Key('reports-export-button'),
                icon: const Icon(AppIcons.import),
                tooltip: context.tr('تصدير التقرير الحالي', 'Export current report'),
                onSelected: (pdf) => _handleExport(pdf: pdf),
                itemBuilder: (itemContext) => [
                  PopupMenuItem(
                    value: false,
                    child: Text(itemContext.tr('تصدير CSV', 'Export CSV')),
                  ),
                  PopupMenuItem(
                    value: true,
                    child: Text(itemContext.l10n.exportPdf),
                  ),
                ],
              ),
            if (_canViewReports)
              IconButton(
                icon: const Icon(AppIcons.refresh),
                tooltip: context.tr('تحديث التقرير', 'Refresh report'),
                onPressed: () {
                  if (_merchantId != null) {
                    context.read<ReportsCubit>().loadReportData(
                      merchantId: _merchantId!,
                      branchId: _branchId,
                    );
                  }
                },
              ),
          ],
          bottom: _canViewReports
              ? TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  indicatorColor: semantic.success,
                  indicatorWeight: 3,
                  tabs: _tabs
                      .map((tab) => Tab(text: tab.localizedName(context.isEnglish)))
                      .toList(),
                )
              : null,
        ),
        body: !_canViewReports
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    StaffAccessAuthorizer.localizedSignInRequiredMessage(
                      context.isEnglish,
                    ),
                    key: const Key('reports-access-restricted'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : BlocBuilder<ReportsCubit, ReportsState>(
                builder: (context, state) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Filter bar for date presets
                      _buildFilterBar(state),

                      // Active Tab Content
                      Expanded(child: _buildTabBody(state)),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Future<void> _openFilterDialog(ReportsState state) async {
    final merchantId = _merchantId;
    if (merchantId == null) return;
    var staff = const <UserProfile>[];
    var customers = const <Customer>[];
    var suppliers = const <Supplier>[];
    var categories = const <Category>[];
    var accounts = const <MoneyAccount>[];
    try {
      if (getIt.isRegistered<StaffRepository>()) {
        staff = await getIt<StaffRepository>().getStaffMembers(
          merchantId: merchantId,
        );
      }
    } catch (_) {}
    try {
      if (getIt.isRegistered<PartyRepository>()) {
        final partyRepo = getIt<PartyRepository>();
        customers = await partyRepo.getCustomers(
          merchantId: merchantId,
          branchId: _branchId,
        );
        suppliers = await partyRepo.getSuppliers(
          merchantId: merchantId,
          branchId: _branchId,
        );
        accounts = await partyRepo.getMoneyAccounts(
          merchantId: merchantId,
          branchId: _branchId,
        );
      }
    } catch (_) {}
    try {
      if (getIt.isRegistered<ProductRepository>()) {
        categories = await getIt<ProductRepository>().getCategories(
          merchantId: merchantId,
          branchId: _branchId,
        );
      }
    } catch (_) {}
    if (!mounted) return;

    var draft = state.filter;
    final applied = await showDialog<ReportFilter>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final allLabel = ctx.tr('الكل', 'All');
          return AlertDialog(
            title: Text(ctx.tr('تصفية التقارير', 'Filter Reports')),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (staff.isNotEmpty)
                      DropdownButtonFormField<String?>(
                        initialValue: draft.staffId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: ctx.tr('الموظف', 'Staff'),
                        ),
                        items: [
                          DropdownMenuItem(value: null, child: Text(allLabel)),
                          for (final u in staff)
                            DropdownMenuItem(value: u.id, child: Text(u.name)),
                        ],
                        onChanged: (v) => setDialogState(
                          () => draft = draft.copyWith(
                            staffId: v,
                            clearStaff: v == null,
                          ),
                        ),
                      ),
                    if (customers.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String?>(
                        initialValue: draft.customerId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: ctx.tr('العميل', 'Customer'),
                        ),
                        items: [
                          DropdownMenuItem(value: null, child: Text(allLabel)),
                          for (final c in customers)
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (v) => setDialogState(
                          () => draft = draft.copyWith(
                            customerId: v,
                            clearCustomer: v == null,
                          ),
                        ),
                      ),
                    ],
                    if (suppliers.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String?>(
                        initialValue: draft.supplierId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: ctx.tr('المورد', 'Supplier'),
                        ),
                        items: [
                          DropdownMenuItem(value: null, child: Text(allLabel)),
                          for (final s in suppliers)
                            DropdownMenuItem(value: s.id, child: Text(s.name)),
                        ],
                        onChanged: (v) => setDialogState(
                          () => draft = draft.copyWith(
                            supplierId: v,
                            clearSupplier: v == null,
                          ),
                        ),
                      ),
                    ],
                    if (categories.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String?>(
                        initialValue: draft.categoryId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: ctx.tr('التصنيف', 'Category'),
                        ),
                        items: [
                          DropdownMenuItem(value: null, child: Text(allLabel)),
                          for (final c in categories)
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (v) => setDialogState(
                          () => draft = draft.copyWith(
                            categoryId: v,
                            clearCategory: v == null,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: draft.paymentMethod,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: ctx.tr('طريقة الدفع', 'Payment Method'),
                      ),
                      items: [
                        DropdownMenuItem(value: null, child: Text(allLabel)),
                        for (final m in PaymentMethod.values)
                          DropdownMenuItem(
                            value: m.name,
                            child: Text(m.localizedName(ctx.isEnglish)),
                          ),
                      ],
                      onChanged: (v) => setDialogState(
                        () => draft = draft.copyWith(
                          paymentMethod: v,
                          clearPaymentMethod: v == null,
                        ),
                      ),
                    ),
                    if (accounts.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String?>(
                        initialValue: draft.moneyAccountId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: ctx.tr('الحساب / الخزينة', 'Account / Cashbox'),
                        ),
                        items: [
                          DropdownMenuItem(value: null, child: Text(allLabel)),
                          for (final a in accounts)
                            DropdownMenuItem(value: a.id, child: Text(a.name)),
                        ],
                        onChanged: (v) => setDialogState(
                          () => draft = draft.copyWith(
                            moneyAccountId: v,
                            clearMoneyAccount: v == null,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, const ReportFilter.empty()),
                child: Text(ctx.tr('مسح الكل', 'Clear All')),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, draft),
                child: Text(ctx.l10n.apply),
              ),
            ],
          );
        },
      ),
    );
    if (applied != null && mounted) {
      context.read<ReportsCubit>().updateFilter(
        applied,
        merchantId: merchantId,
        branchId: _branchId,
      );
    }
  }

  Future<void> _sharePartyStatement(
    DebtorPartyItem party,
    PartyType partyType,
  ) async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) return;
    try {
      var businessName = 'Mini Business OS';
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          businessName = (await getIt<SettingsRepository>().getSettings(
            merchantId,
            branchId: branchId,
          )).businessName;
        } catch (_) {}
      }
      final txs = getIt.isRegistered<PartyRepository>()
          ? await getIt<PartyRepository>().getPartyTransactions(
              party.partyId,
              partyType,
              merchantId: merchantId,
              branchId: branchId,
            )
          : const <PartyTransaction>[];
      final docs = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final bytes = await docs.buildPartyStatementPdf(
        branchId: branchId,
        businessName: businessName,
        partyName: party.name,
        partyId: party.partyId,
        currentBalance: party.balance,
        transactions: txs,
      );
      final result = await widget.exportDestination.deliver(
        name: 'statement-${party.partyId}.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? context.tr('تم حفظ كشف الحساب PDF', 'Account statement PDF saved')
            : context.tr('تم فتح المشاركة لكشف الحساب', 'Opened share sheet for account statement'),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تعذر مشاركة كشف الحساب: $e', 'Failed to share account statement: $e'),
        type: AppSnackBarType.error,
      );
    }
  }

  Widget _buildFilterBar(ReportsState state) {
    final semantic = AppSemanticColors.of(context);
    final isEnglish = context.isEnglish;
    final formattedRange =
        '${context.l10n.formatDate(state.dateRange.firstDay)} - ${context.l10n.formatDate(state.dateRange.lastDay)}';

    final isPointInTimeTab =
        state.selectedTab == ReportsTab.inventory ||
        state.selectedTab == ReportsTab.debts;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        border: Border(bottom: BorderSide(color: semantic.gridDivider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip(
                    label: ReportDateFilterType.today.localizedName(isEnglish),
                    type: ReportDateFilterType.today,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: ReportDateFilterType.yesterday.localizedName(isEnglish),
                    type: ReportDateFilterType.yesterday,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: ReportDateFilterType.thisWeek.localizedName(isEnglish),
                    type: ReportDateFilterType.thisWeek,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: ReportDateFilterType.thisMonth.localizedName(isEnglish),
                    type: ReportDateFilterType.thisMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: ReportDateFilterType.lastMonth.localizedName(isEnglish),
                    type: ReportDateFilterType.lastMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: '${ReportDateFilterType.custom.localizedName(isEnglish)} 📅',
                    type: ReportDateFilterType.custom,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ActionChip(
                    key: const Key('reports-filter-button'),
                    avatar: const Icon(AppIcons.filter, size: 16),
                    label: Text(
                      state.filter.hasActiveFilters
                          ? context.tr(
                              'تصفية (${state.filter.activeCount})',
                              'Filter (${state.filter.activeCount})',
                            )
                          : context.tr('تصفية', 'Filter'),
                    ),
                    onPressed: () => _openFilterDialog(state),
                  ),
                  if (state.filter.hasActiveFilters) ...[
                    const SizedBox(width: AppSpacing.xs),
                    IconButton(
                      key: const Key('reports-clear-filters-button'),
                      tooltip: context.tr('مسح الفلاتر', 'Clear filters'),
                      icon: const Icon(AppIcons.close, size: 18),
                      onPressed: () {
                        if (_merchantId != null) {
                          context.read<ReportsCubit>().clearFilters(
                            merchantId: _merchantId!,
                            branchId: _branchId,
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: semantic.innerTile,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              isPointInTimeTab
                  ? context.tr('الرصيد الفعلي الحالي', 'Current Actual Balance')
                  : formattedRange,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: semantic.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required ReportDateFilterType type,
    required ReportDateFilterType selectedType,
    required ReportDateRange currentRange,
  }) {
    final isSelected = type == selectedType;

    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => _handleDateFilterChange(type, currentRange),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildTabBody(ReportsState state) {
    if (state.isLoading) {
      return const LoadingView(items: 4, gridStyle: true);
    }

    if (state.errorMessage != null) {
      return ErrorStateView(
        message: state.errorMessage!,
        onRetry: () {
          if (_merchantId != null) {
            context.read<ReportsCubit>().loadReportData(
              merchantId: _merchantId!,
              branchId: _branchId,
            );
          }
        },
      );
    }

    switch (state.selectedTab) {
      case ReportsTab.dailyClosing:
        return DailyClosingView(
          summary:
              state.dailyClosing ??
              DailyClosingSummary.empty(
                merchantId: _merchantId ?? 'm-default',
                branchId: _branchId,
                date: state.dateRange.firstDay,
              ),
        );

      case ReportsTab.sales:
        return SalesProfitView(
          report:
              state.salesReport ??
              SalesReport.empty(
                startDate: state.dateRange.startInclusive,
                endDate: state.dateRange.endExclusive,
              ),
        );

      case ReportsTab.profit:
        return ProfitLossView(
          report:
              state.profitLossReport ??
              ProfitLossReport.empty(
                startDate: state.dateRange.startInclusive,
                endDate: state.dateRange.endExclusive,
              ),
        );

      case ReportsTab.inventory:
        return InventoryReportView(
          report: state.inventoryReport ?? InventoryValuationReport.empty(),
        );

      case ReportsTab.debts:
        final authz = getIt<StaffAccessAuthorizer>();
        return DebtsReportView(
          report: state.debtsReport ?? DebtsAgingReport.empty(),
          canOpenParty: authz.canAccess(
            AppCapability.viewParties,
            branchId: _branchId,
          ),
          canRecordReceipt: authz.canAccess(
            AppCapability.recordReceipt,
            branchId: _branchId,
          ),
          canRecordDisbursement: authz.canAccess(
            AppCapability.recordDisbursement,
            branchId: _branchId,
          ),
          canExportStatement: _canExport,
          onOpenCustomer: (c) =>
              _pushAndRefresh('/parties/details/customer/${c.partyId}'),
          onOpenSupplier: (s) =>
              _pushAndRefresh('/parties/details/supplier/${s.partyId}'),
          onCollectCustomer: (_) => _pushAndRefresh('/receipts/new'),
          onPaySupplier: (_) => _pushAndRefresh('/disbursements/new'),
          onShareCustomerStatement: (c) =>
              _sharePartyStatement(c, PartyType.customer),
          onShareSupplierStatement: (s) =>
              _sharePartyStatement(s, PartyType.supplier),
        );

      case ReportsTab.operations:
        final authz = getIt<StaffAccessAuthorizer>();
        return OperationsReportView(
          onNavigate: _pushAndRefresh,
          report:
              state.operationsReport ??
              OperationsActivityReport.empty(
                startDate: state.dateRange.startInclusive,
                endDate: state.dateRange.endExclusive,
              ),
          canViewInventory: authz.canAccess(
            AppCapability.viewInventory,
            branchId: _branchId,
          ),
          canViewParties: authz.canAccess(
            AppCapability.viewParties,
            branchId: _branchId,
          ),
          canManageShifts: authz.canAccess(
            AppCapability.manageShifts,
            branchId: _branchId,
          ),
          canManageStaff: authz.canAccess(
            AppCapability.manageStaff,
            branchId: _branchId,
          ),
        );

      case ReportsTab.manufacturing:
        return ManufacturingReportView(
          report:
              state.manufacturingReport ??
              ManufacturingReport.empty(
                startDate: state.dateRange.startInclusive,
                endDate: state.dateRange.endExclusive,
              ),
          onOpenOrder: (id) => _pushAndRefresh('/manufacturing/orders/$id'),
        );
    }
  }
}
