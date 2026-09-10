import '../models/daily_closing_summary.dart';
import '../models/debts_aging_report.dart';
import '../models/inventory_valuation_report.dart';
import '../models/profit_loss_report.dart';
import '../models/sales_report.dart';

abstract class ReportRepository {
  /// Fetches daily operational closing summary for a single date (Z-Report)
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
  });

  /// Fetches sales performance, top products, categories and cashier breakdown
  Future<SalesReport> getSalesReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  });

  /// Fetches stock capital valuation, potential revenue and low-stock alerts
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
  });

  /// Fetches customer receivables and supplier payables with debt aging analysis
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
  });

  /// Computes revenue, cost of goods sold, gross profit and net operating profit
  Future<ProfitLossReport> getProfitLossReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
  });
}
