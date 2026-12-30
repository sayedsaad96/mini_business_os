import 'package:equatable/equatable.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/manufacturing_report.dart';
import '../../domain/models/operations_activity_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/report_filter.dart';
import '../../domain/models/sales_report.dart';

enum ReportsTab {
  dailyClosing,
  sales,
  profit,
  inventory,
  debts,
  operations,
  manufacturing,
}

extension ReportsTabX on ReportsTab {
  String get arabicName {
    switch (this) {
      case ReportsTab.dailyClosing:
        return 'إقفال اليومية';
      case ReportsTab.sales:
        return 'المبيعات والأصناف';
      case ReportsTab.profit:
        return 'الأرباح والخسائر';
      case ReportsTab.inventory:
        return 'تقييم المخزون';
      case ReportsTab.debts:
        return 'الديون والآجل';
      case ReportsTab.operations:
        return 'العمليات والخزينة';
      case ReportsTab.manufacturing:
        return 'التصنيع والإنتاج';
    }
  }

  String get englishName {
    switch (this) {
      case ReportsTab.dailyClosing:
        return 'Daily Closing';
      case ReportsTab.sales:
        return 'Sales & Items';
      case ReportsTab.profit:
        return 'Profit & Loss';
      case ReportsTab.inventory:
        return 'Inventory Valuation';
      case ReportsTab.debts:
        return 'Debts & Aging';
      case ReportsTab.operations:
        return 'Operations & Treasury';
      case ReportsTab.manufacturing:
        return 'Manufacturing';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

class ReportsState extends Equatable {
  final ReportsTab selectedTab;
  final ReportDateRange dateRange;
  final ReportFilter filter;
  final bool isLoading;
  final String? errorMessage;

  final DailyClosingSummary? dailyClosing;
  final SalesReport? salesReport;
  final ProfitLossReport? profitLossReport;
  final InventoryValuationReport? inventoryReport;
  final DebtsAgingReport? debtsReport;
  final OperationsActivityReport? operationsReport;
  final ManufacturingReport? manufacturingReport;
  final String? exportedCsv;

  const ReportsState({
    required this.selectedTab,
    required this.dateRange,
    this.filter = const ReportFilter.empty(),
    this.isLoading = false,
    this.errorMessage,
    this.dailyClosing,
    this.salesReport,
    this.profitLossReport,
    this.inventoryReport,
    this.debtsReport,
    this.operationsReport,
    this.manufacturingReport,
    this.exportedCsv,
  });

  factory ReportsState.initial() {
    return ReportsState(
      selectedTab: ReportsTab.dailyClosing,
      dateRange: ReportDateRange.fromType(ReportDateFilterType.today),
      filter: const ReportFilter.empty(),
    );
  }

  ReportsState copyWith({
    ReportsTab? selectedTab,
    ReportDateRange? dateRange,
    ReportFilter? filter,
    bool? isLoading,
    String? errorMessage,
    DailyClosingSummary? dailyClosing,
    SalesReport? salesReport,
    ProfitLossReport? profitLossReport,
    InventoryValuationReport? inventoryReport,
    DebtsAgingReport? debtsReport,
    OperationsActivityReport? operationsReport,
    ManufacturingReport? manufacturingReport,
    String? exportedCsv,
    bool clearExportedCsv = false,
  }) {
    return ReportsState(
      selectedTab: selectedTab ?? this.selectedTab,
      dateRange: dateRange ?? this.dateRange,
      filter: filter ?? this.filter,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      dailyClosing: dailyClosing ?? this.dailyClosing,
      salesReport: salesReport ?? this.salesReport,
      profitLossReport: profitLossReport ?? this.profitLossReport,
      inventoryReport: inventoryReport ?? this.inventoryReport,
      debtsReport: debtsReport ?? this.debtsReport,
      operationsReport: operationsReport ?? this.operationsReport,
      manufacturingReport: manufacturingReport ?? this.manufacturingReport,
      exportedCsv: clearExportedCsv ? null : (exportedCsv ?? this.exportedCsv),
    );
  }

  @override
  List<Object?> get props => [
        selectedTab,
        dateRange,
        filter,
        isLoading,
        errorMessage,
        dailyClosing,
        salesReport,
        profitLossReport,
        inventoryReport,
        debtsReport,
        operationsReport,
        manufacturingReport,
        exportedCsv,
      ];
}
