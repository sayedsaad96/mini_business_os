import 'package:equatable/equatable.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/profit_loss_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/sales_report.dart';

enum ReportsTab {
  dailyClosing,
  sales,
  profit,
  inventory,
  debts,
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
    }
  }
}

class ReportsState extends Equatable {
  final ReportsTab selectedTab;
  final ReportDateRange dateRange;
  final bool isLoading;
  final String? errorMessage;

  final DailyClosingSummary? dailyClosing;
  final SalesReport? salesReport;
  final ProfitLossReport? profitLossReport;
  final InventoryValuationReport? inventoryReport;
  final DebtsAgingReport? debtsReport;
  final String? exportedCsv;

  const ReportsState({
    required this.selectedTab,
    required this.dateRange,
    this.isLoading = false,
    this.errorMessage,
    this.dailyClosing,
    this.salesReport,
    this.profitLossReport,
    this.inventoryReport,
    this.debtsReport,
    this.exportedCsv,
  });

  factory ReportsState.initial() {
    return ReportsState(
      selectedTab: ReportsTab.dailyClosing,
      dateRange: ReportDateRange.fromType(ReportDateFilterType.today),
    );
  }

  ReportsState copyWith({
    ReportsTab? selectedTab,
    ReportDateRange? dateRange,
    bool? isLoading,
    String? errorMessage,
    DailyClosingSummary? dailyClosing,
    SalesReport? salesReport,
    ProfitLossReport? profitLossReport,
    InventoryValuationReport? inventoryReport,
    DebtsAgingReport? debtsReport,
    String? exportedCsv,
    bool clearExportedCsv = false,
  }) {
    return ReportsState(
      selectedTab: selectedTab ?? this.selectedTab,
      dateRange: dateRange ?? this.dateRange,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      dailyClosing: dailyClosing ?? this.dailyClosing,
      salesReport: salesReport ?? this.salesReport,
      profitLossReport: profitLossReport ?? this.profitLossReport,
      inventoryReport: inventoryReport ?? this.inventoryReport,
      debtsReport: debtsReport ?? this.debtsReport,
      exportedCsv: clearExportedCsv ? null : (exportedCsv ?? this.exportedCsv),
    );
  }

  @override
  List<Object?> get props => [
        selectedTab,
        dateRange,
        isLoading,
        errorMessage,
        dailyClosing,
        salesReport,
        profitLossReport,
        inventoryReport,
        debtsReport,
        exportedCsv,
      ];
}
