import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/services/csv_export_service.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/sales_report.dart';
import '../../domain/repositories/report_repository.dart';
import 'reports_state.dart';

class ReportsCubit extends Cubit<ReportsState> {
  final ReportRepository _reportRepository;
  final CsvExportService _csvExportService;
  String? _businessTimeZoneId;

  ReportsCubit(this._reportRepository, this._csvExportService)
      : super(ReportsState.initial());

  void selectTab(ReportsTab tab) {
    emit(state.copyWith(selectedTab: tab, clearExportedCsv: true));
  }

  void configureBranchTimeZone(String id) {
    _businessTimeZoneId = id;
    final current = state.dateRange;
    final isCustom = current.type == ReportDateFilterType.custom;
    emit(state.copyWith(
      dateRange: ReportDateRange.fromType(
        current.type,
        customStart: isCustom ? current.firstDay : null,
        customEnd: isCustom ? current.lastDay : null,
        businessTimeZoneId: id,
      ),
      clearExportedCsv: true,
    ));
  }

  Future<void> changeDateFilter(
    ReportDateFilterType filter, {
    DateTime? customStart,
    DateTime? customEnd,
    required String merchantId,
    String? branchId,
  }) async {
    final newRange = ReportDateRange.fromType(
      filter,
      customStart: customStart,
      customEnd: customEnd,
      businessTimeZoneId: _businessTimeZoneId,
    );
    emit(state.copyWith(dateRange: newRange, clearExportedCsv: true));
    await loadReportData(merchantId: merchantId, branchId: branchId);
  }

  Future<void> loadReportData({
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null, clearExportedCsv: true));

    try {
      final start = state.dateRange.startInclusive;
      final end = state.dateRange.endExclusive;

      switch (state.selectedTab) {
        case ReportsTab.dailyClosing:
          final summary = await _reportRepository.getDailyClosingSummary(
            merchantId: merchantId,
            branchId: branchId,
            date: state.dateRange.firstDay,
          );
          emit(state.copyWith(
            isLoading: false,
            dailyClosing: summary,
          ));
          break;

        case ReportsTab.sales:
          final sales = await _reportRepository.getSalesReport(
            merchantId: merchantId,
            branchId: branchId,
            startDate: start,
            endDate: end,
          );
          emit(state.copyWith(
            isLoading: false,
            salesReport: sales,
          ));
          break;

        case ReportsTab.profit:
          final pl = await _reportRepository.getProfitLossReport(
            merchantId: merchantId,
            branchId: branchId,
            startDate: start,
            endDate: end,
          );
          emit(state.copyWith(
            isLoading: false,
            profitLossReport: pl,
          ));
          break;

        case ReportsTab.inventory:
          final inv = await _reportRepository.getInventoryValuationReport(
            merchantId: merchantId,
            branchId: branchId,
          );
          emit(state.copyWith(
            isLoading: false,
            inventoryReport: inv,
          ));
          break;

        case ReportsTab.debts:
          final debts = await _reportRepository.getDebtsAgingReport(
            merchantId: merchantId,
            branchId: branchId,
          );
          emit(state.copyWith(
            isLoading: false,
            debtsReport: debts,
          ));
          break;
      }
    } catch (e) {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: 'تعذر تحميل التقرير: ${e.toString()}',
      ));
    }
  }

  String? exportCurrentReportToCsv() {
    String? csv;
    switch (state.selectedTab) {
      case ReportsTab.dailyClosing:
        final s = state.dailyClosing ??
            DailyClosingSummary.empty(
              merchantId: 'm-default',
              date: state.dateRange.firstDay,
            );
        csv = _csvExportService.exportDailyClosing(s);
        break;
      case ReportsTab.sales:
        final s = state.salesReport ??
            SalesReport.empty(
              startDate: state.dateRange.startInclusive,
              endDate: state.dateRange.endExclusive,
            );
        csv = _csvExportService.exportSalesReport(s);
        break;
      case ReportsTab.profit:
        final report = state.profitLossReport;
        if (report == null) return null;
        csv = _csvExportService.exportProfitLoss(report);
        break;
      case ReportsTab.inventory:
        final s = state.inventoryReport ?? InventoryValuationReport.empty();
        csv = _csvExportService.exportInventoryValuation(s);
        break;
      case ReportsTab.debts:
        final s = state.debtsReport ?? DebtsAgingReport.empty();
        csv = _csvExportService.exportDebtsAging(s);
        break;
    }

    emit(state.copyWith(exportedCsv: csv));
    return csv;
  }
}
