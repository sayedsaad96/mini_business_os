import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../data/services/branch_business_time_settings.dart';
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
  const ReportsDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<ReportsCubit>(),
      child: const _ReportsDashboardView(),
    );
  }
}

class _ReportsDashboardView extends StatefulWidget {
  const _ReportsDashboardView();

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
    return !auth.isLocked && user != null && user.isActive && user.isOwner &&
        session != null && user.id == session.userId &&
        user.merchantId == _merchantId && session.merchantId == _merchantId &&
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
                icon: const Icon(Icons.schedule_rounded),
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
        return StatefulBuilder(builder: (context, setDialogState) {
          final search = query.trim().toLowerCase();
          final zones = BusinessTimeZone.ids
              .where((id) =>
                  id.toLowerCase().contains(search) ||
                  (_zoneLabels[id]?.contains(search) ?? false))
              .toList();
          return AlertDialog(
            title: const Text('المنطقة الزمنية للفرع'),
            content: SizedBox(
              width: 400,
              height: 400,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'بحث عن منطقة زمنية',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) => setDialogState(() => query = value),
                ),
                Expanded(child: ListView.builder(
                  itemCount: zones.length,
                  itemBuilder: (context, index) {
                    final zone = zones[index];
                    final label = _zoneLabels[zone];
                    return ListTile(
                      title: Text(
                        label ?? zone,
                        textDirection: label == null ? TextDirection.ltr : null,
                      ),
                      subtitle: label == null
                          ? null
                          : Text(zone, textDirection: TextDirection.ltr),
                      trailing: zone == choice ? const Icon(Icons.check) : null,
                      onTap: () => setDialogState(() => choice = zone),
                    );
                  },
                )),
              ]),
            ),
            actions: [TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ), TextButton(
              onPressed: () => Navigator.pop(dialogContext, choice),
              child: const Text('حفظ'),
            )],
          );
        });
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
        merchantId: merchantId, branchId: branchId, timeZoneId: selected,
      );
      if (!mounted) return;
      setState(() => _timeZoneId = selected);
      final cubit = context.read<ReportsCubit>();
      cubit.configureBranchTimeZone(selected);
      cubit.loadReportData(merchantId: merchantId, branchId: branchId);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ المنطقة الزمنية للفرع')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ المنطقة الزمنية للفرع')),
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
        builder: (context, child) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          );
        },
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

  Future<void> _handleExportCsv() async {
    final cubit = context.read<ReportsCubit>();
    final csv = cubit.exportCurrentReportToCsv();

    if (csv != null && csv.isNotEmpty) {
      try {
        Clipboard.setData(ClipboardData(text: csv));
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تم نسخ بيانات التقرير بتنسيق Excel CSV إلى الحافظة بنجاح (${cubit.state.selectedTab.arabicName})',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            backgroundColor: AppTheme.emeraldAction,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لا توجد بيانات متاحة للتصدير في هذا التقرير حالياً'),
            backgroundColor: AppTheme.amberWarning,
          ),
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير والتحليلات واليومية'),
          actions: [
            _buildTimeZoneAction(),
            IconButton(
              icon: const Icon(Icons.file_download_outlined),
              tooltip: 'تصدير التقرير الحالي إلى CSV (Excel)',
              onPressed: _handleExportCsv,
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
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
            indicatorColor: Colors.white,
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
                Expanded(
                  child: _buildTabBody(state),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterBar(ReportsState state) {
    final dateFormat = DateFormat('yyyy/MM/dd');
    final formattedRange =
        '${dateFormat.format(state.dateRange.firstDay)} - ${dateFormat.format(state.dateRange.lastDay)}';

    final isPointInTimeTab = state.selectedTab == ReportsTab.inventory ||
        state.selectedTab == ReportsTab.debts;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0)),
        ),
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
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'أمس',
                    type: ReportDateFilterType.yesterday,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'هذا الأسبوع',
                    type: ReportDateFilterType.thisWeek,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'هذا الشهر',
                    type: ReportDateFilterType.thisMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'الشهر الماضي',
                    type: ReportDateFilterType.lastMonth,
                    selectedType: state.dateRange.type,
                    currentRange: state.dateRange,
                  ),
                  const SizedBox(width: 8),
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
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              isPointInTimeTab ? 'الرصيد الفعلي الحالي' : formattedRange,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.slateSecondary,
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
      selectedColor: AppTheme.slatePrimary,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? Colors.white : AppTheme.slatePrimary,
      ),
      backgroundColor: const Color(0xFFF8FAFC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? AppTheme.slatePrimary : const Color(0xFFE2E8F0),
        ),
      ),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildTabBody(ReportsState state) {
    if (state.isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (state.errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  size: 48, color: AppTheme.roseDanger),
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                style: const TextStyle(fontSize: 14, color: AppTheme.slatePrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  if (_merchantId != null) {
                    context.read<ReportsCubit>().loadReportData(
                          merchantId: _merchantId!,
                          branchId: _branchId,
                        );
                  }
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }

    switch (state.selectedTab) {
      case ReportsTab.dailyClosing:
        return DailyClosingView(
          summary: state.dailyClosing ??
              DailyClosingSummary.empty(
                merchantId: _merchantId ?? 'm-default',
                branchId: _branchId,
                date: state.dateRange.firstDay,
              ),
        );

      case ReportsTab.sales:
        return SalesProfitView(
          report: state.salesReport ??
              SalesReport.empty(
                startDate: state.dateRange.startInclusive,
                endDate: state.dateRange.endExclusive,
              ),
        );

      case ReportsTab.profit:
        return ProfitLossView(
          report: state.profitLossReport ??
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
