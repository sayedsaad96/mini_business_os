import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../data/services/csv_export_service.dart';
import '../../domain/models/daily_closing_summary.dart';
import '../../domain/models/debts_aging_report.dart';
import '../../domain/models/inventory_valuation_report.dart';
import '../../domain/models/manufacturing_report.dart';
import '../../domain/models/operations_activity_report.dart';
import '../../domain/models/report_date_filter.dart';
import '../../domain/models/report_filter.dart';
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

  Future<void> updateFilter(
    ReportFilter filter, {
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(filter: filter, clearExportedCsv: true));
    await loadReportData(merchantId: merchantId, branchId: branchId);
  }

  Future<void> clearFilters({
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(
      filter: const ReportFilter.empty(),
      clearExportedCsv: true,
    ));
    await loadReportData(merchantId: merchantId, branchId: branchId);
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
      final activeFilter = state.filter.isEmpty ? null : state.filter;
      final effectiveBranchId = activeFilter?.branchId ?? branchId;

      switch (state.selectedTab) {
        case ReportsTab.dailyClosing:
          final summary = await _reportRepository.getDailyClosingSummary(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            date: state.dateRange.firstDay,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            dailyClosing: summary,
          ));
          break;

        case ReportsTab.sales:
          final sales = await _reportRepository.getSalesReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            startDate: start,
            endDate: end,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            salesReport: sales,
          ));
          break;

        case ReportsTab.profit:
          final pl = await _reportRepository.getProfitLossReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            startDate: start,
            endDate: end,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            profitLossReport: pl,
          ));
          break;

        case ReportsTab.inventory:
          final inv = await _reportRepository.getInventoryValuationReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            inventoryReport: inv,
          ));
          break;

        case ReportsTab.debts:
          final debts = await _reportRepository.getDebtsAgingReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            debtsReport: debts,
          ));
          break;

        case ReportsTab.operations:
          final ops = await _reportRepository.getOperationsReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            startDate: start,
            endDate: end,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            operationsReport: ops,
          ));
          break;

        case ReportsTab.manufacturing:
          final mfg = await _reportRepository.getManufacturingReport(
            merchantId: merchantId,
            branchId: effectiveBranchId,
            startDate: start,
            endDate: end,
            filter: activeFilter,
          );
          emit(state.copyWith(
            isLoading: false,
            manufacturingReport: mfg,
          ));
          break;
      }
    } catch (e) {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: l10n(
          'تعذر تحميل التقرير: ${e.toString()}',
          'Failed to load report: ${e.toString()}',
        ),
      ));
    }
  }

  String? exportCurrentReportToCsv() {
    String? csv;
    final activeFilter = state.filter.isEmpty ? null : state.filter;
    switch (state.selectedTab) {
      case ReportsTab.dailyClosing:
        final s = state.dailyClosing ??
            DailyClosingSummary.empty(
              merchantId: 'm-default',
              date: state.dateRange.firstDay,
            );
        csv = _csvExportService.exportDailyClosing(s, filter: activeFilter);
        break;
      case ReportsTab.sales:
        final s = state.salesReport ??
            SalesReport.empty(
              startDate: state.dateRange.startInclusive,
              endDate: state.dateRange.endExclusive,
            );
        csv = _csvExportService.exportSalesReport(s, filter: activeFilter);
        break;
      case ReportsTab.profit:
        final report = state.profitLossReport;
        if (report == null) return null;
        csv = _csvExportService.exportProfitLoss(report, filter: activeFilter);
        break;
      case ReportsTab.inventory:
        final s = state.inventoryReport ?? InventoryValuationReport.empty();
        csv = _csvExportService.exportInventoryValuation(s, filter: activeFilter);
        break;
      case ReportsTab.debts:
        final s = state.debtsReport ?? DebtsAgingReport.empty();
        csv = _csvExportService.exportDebtsAging(s, filter: activeFilter);
        break;
      case ReportsTab.operations:
        final s = state.operationsReport ??
            OperationsActivityReport.empty(
              startDate: state.dateRange.startInclusive,
              endDate: state.dateRange.endExclusive,
            );
        csv = _csvExportService.exportOperationsReport(s, filter: activeFilter);
        break;
      case ReportsTab.manufacturing:
        final s = state.manufacturingReport ??
            ManufacturingReport.empty(
              startDate: state.dateRange.startInclusive,
              endDate: state.dateRange.endExclusive,
            );
        csv = _csvExportService.exportManufacturingReport(s, filter: activeFilter);
        break;
    }

    emit(state.copyWith(exportedCsv: csv));
    return csv;
  }
}
