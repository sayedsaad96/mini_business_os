import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../data/services/branch_business_time_settings.dart';
import '../../data/services/report_file_export.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/sales_report.dart';
import '../cubit/reports_cubit.dart';
import '../cubit/reports_state.dart';
import '../widgets/daily_closing_view.dart';
import '../widgets/debts_report_view.dart';
import '../widgets/inventory_report_view.dart';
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
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String? _merchantId;
  String? _branchId;
  String _timeZoneId = BusinessTimeZone.defaultId;
  static const _zoneLabels = {
    'Africa/Cairo': 'القاهرة',
    'Asia/Riyadh': 'الرياض',
    'Asia/Dubai': 'دبي',
    'Europe/London': 'لندن',
    'America/New_York': 'نيويورك',
  };

  final List<ReportsTab> _tabs = [
    ReportsTab.dailyClosing,
    ReportsTab.sales,
    ReportsTab.profit,
    ReportsTab.inventory,
    ReportsTab.debts,
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    _tabController.addListener(_handleTabSelection);
    _initMerchantContext();
  }

  void _handleTabSelection() {
    if (_tabController.indexIsChanging) return;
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

      if (mounted) {
        setState(() {
          _merchantId = merchant?.id ?? 'm-default';
          _branchId = branch?.id;
          _timeZoneId = branch?.businessTimeZone ?? BusinessTimeZone.defaultId;
        });

        context.read<ReportsCubit>().configureBranchTimeZone(_timeZoneId);
        context.read<ReportsCubit>().loadReportData(
          merchantId: _merchantId!,
          branchId: _branchId,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _merchantId = 'm-default';
          _branchId = null;
          _timeZoneId = BusinessTimeZone.defaultId;
        });
        context.read<ReportsCubit>().configureBranchTimeZone(_timeZoneId);
        context.read<ReportsCubit>().loadReportData(
          merchantId: _merchantId!,
          branchId: _branchId,
        );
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
                tooltip: 'المنطقة الزمنية للفرع',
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
            final zones = BusinessTimeZone.ids
                .where(
                  (id) =>
                      id.toLowerCase().contains(search) ||
                      (_zoneLabels[id]?.contains(search) ?? false),
                )
                .toList();
            return AlertDialog(
              title: const Text('المنطقة الزمنية للفرع'),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'بحث عن منطقة زمنية',
                        prefixIcon: Icon(AppIcons.search),
                      ),
                      onChanged: (value) => setDialogState(() => query = value),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: zones.length,
                        itemBuilder: (context, index) {
                          final zone = zones[index];
                          final label = _zoneLabels[zone];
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
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, choice),
                  child: const Text('حفظ'),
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
        'تم حفظ المنطقة الزمنية للفرع',
        type: AppSnackBarType.success,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'تعذر حفظ المنطقة الزمنية للفرع',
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
    final cubit = context.read<ReportsCubit>();
    final state = cubit.state;
    final available = switch (state.selectedTab) {
      ReportsTab.dailyClosing => state.dailyClosing != null,
      ReportsTab.sales => state.salesReport != null,
      ReportsTab.profit => state.profitLossReport != null,
      ReportsTab.inventory => state.inventoryReport != null,
      ReportsTab.debts => state.debtsReport != null,
    };
    if (state.isLoading || state.errorMessage != null || !available) {
      showAppSnackBar(
        context,
        'لا توجد بيانات متاحة للتصدير حالياً',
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
            ? 'تم حفظ التقرير'
            : 'تم فتح المشاركة للتقرير',
        type: AppSnackBarType.success,
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          'تعذر تصدير التقرير',
          type: AppSnackBarType.warning,
        );
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير والتحليلات واليومية'),
        actions: [
          _buildTimeZoneAction(),
          PopupMenuButton<bool>(
            icon: const Icon(AppIcons.import),
            tooltip: 'تصدير التقرير الحالي',
            onSelected: (pdf) => _handleExport(pdf: pdf),
            itemBuilder: (_) => const [
              PopupMenuItem(value: false, child: Text('تصدير CSV (Excel)')),
              PopupMenuItem(value: true, child: Text('تصدير PDF')),
            ],
          ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'تحديث التقرير',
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
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: semantic.success,
          indicatorWeight: 3,
          tabs: _tabs.map((tab) => Tab(text: tab.arabicName)).toList(),
        ),
      ),
      body: BlocBuilder<ReportsCubit, ReportsState>(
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
    );
  }

  Widget _buildFilterBar(ReportsState state) {
    final semantic = AppSemanticColors.of(context);
    final dateFormat = DateFormat('yyyy/MM/dd');
    final formattedRange =
        '${dateFormat.format(state.dateRange.firstDay)} - ${dateFormat.format(state.dateRange.lastDay)}';

    final isPointInTimeTab =
        state.selectedTab == ReportsTab.inventory ||
        state.selectedTab == ReportsTab.debts;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        border: Border(bottom: BorderSide(color: semantic.cardBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip(
                    label: 'اليوم',
                    type: ReportDateFilterType.today,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: 'أمس',
                    type: ReportDateFilterType.yesterday,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: 'هذا الأسبوع',
                    type: ReportDateFilterType.thisWeek,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: 'هذا الشهر',
                    type: ReportDateFilterType.thisMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: 'الشهر الماضي',
                    type: ReportDateFilterType.lastMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _buildFilterChip(
                    label: 'فترة مخصصة 📅',
                    type: ReportDateFilterType.custom,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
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
              isPointInTimeTab ? 'الرصيد الفعلي الحالي' : formattedRange,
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
        return DebtsReportView(
          report: state.debtsReport ?? DebtsAgingReport.empty(),
        );
    }
  }
}
