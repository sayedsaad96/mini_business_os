import '../models/daily_closing_summary.dart';
import '../models/debts_aging_report.dart';
import '../models/inventory_valuation_report.dart';
import '../models/manufacturing_report.dart';
import '../models/operations_activity_report.dart';
import '../models/profit_loss_report.dart';
import '../models/report_filter.dart';
import '../models/sales_report.dart';

abstract class ReportRepository {
  /// Fetches daily operational closing summary for a single date (Z-Report)
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
    ReportFilter? filter,
  });

  /// Fetches sales starting at [startDate] and ending before [endDate].
  Future<SalesReport> getSalesReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  });

  /// Fetches stock capital valuation, potential revenue and low-stock alerts
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  });

  /// Fetches customer receivables and supplier payables with debt aging analysis
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  });

  /// Computes financial results starting at [startDate] and ending before [endDate].
  Future<ProfitLossReport> getProfitLossReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  });

  /// Fetches operational summary covering stock movements, counts, cash/bank
  /// accounts, cheques, shifts, and approvals within `[startDate, endDate)`.
  Future<OperationsActivityReport> getOperationsReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  }) async => OperationsActivityReport.empty(
    startDate: startDate,
    endDate: endDate,
  );

  /// Fetches manufacturing work order costs, WIP value, yield, material usage,
  /// and overhead breakdown within `[startDate, endDate)`.
  Future<ManufacturingReport> getManufacturingReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  }) async => ManufacturingReport.empty(
    startDate: startDate,
    endDate: endDate,
  );
}
