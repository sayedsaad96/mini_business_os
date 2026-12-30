import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/debts_aging_report.dart';
import 'package:mini_business_os/features/reports/domain/models/inventory_valuation_report.dart';
import 'package:mini_business_os/features/reports/domain/models/manufacturing_report.dart';
import 'package:mini_business_os/features/reports/domain/models/operations_activity_report.dart';
import 'package:mini_business_os/features/reports/domain/models/profit_loss_report.dart';
import 'package:mini_business_os/features/reports/domain/models/report_date_filter.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/domain/models/sales_report.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/reports/presentation/cubit/reports_cubit.dart';
import 'package:mini_business_os/features/reports/presentation/cubit/reports_state.dart';

class MockReportRepository implements ReportRepository {
  DailyClosingSummary? dummyClosing;
  SalesReport? dummySales;
  InventoryValuationReport? dummyInventory;
  DebtsAgingReport? dummyDebts;
  ProfitLossReport? dummyProfit;

  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
    ReportFilter? filter,
  }) async {
    return dummyClosing ?? DailyClosingSummary.empty(merchantId: merchantId, date: date);
  }

  @override
  Future<SalesReport> getSalesReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  }) async {
    return dummySales ?? SalesReport.empty(startDate: startDate, endDate: endDate);
  }

  @override
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async {
    return dummyInventory ?? InventoryValuationReport.empty();
  }

  @override
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async {
    return dummyDebts ?? DebtsAgingReport.empty();
  }

  @override
  Future<ProfitLossReport> getProfitLossReport({
    required String merchantId,
    String? branchId,
    required DateTime startDate,
    required DateTime endDate,
    ReportFilter? filter,
  }) async {
    return dummyProfit ?? ProfitLossReport.empty(startDate: startDate, endDate: endDate);
  }

  @override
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

  @override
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

void main() {
  late MockReportRepository repo;
  late CsvExportService csvService;
  late ReportsCubit cubit;

  const merchantId = 'm-test';
  const branchId = 'b-test';

  setUp(() {
    repo = MockReportRepository();
    csvService = CsvExportService();
    cubit = ReportsCubit(repo, csvService);
  });

  tearDown(() {
    cubit.close();
  });

  group('ReportsCubit Unit Tests', () {
    test('initial state has default tab dailyClosing and today date filter', () {
      expect(cubit.state.selectedTab, ReportsTab.dailyClosing);
      expect(cubit.state.dateRange.type, ReportDateFilterType.today);
      expect(cubit.state.isLoading, isFalse);
    });

    test('selectTab transitions active tab and clears export', () {
      cubit.selectTab(ReportsTab.inventory);
      expect(cubit.state.selectedTab, ReportsTab.inventory);

      cubit.selectTab(ReportsTab.sales);
      expect(cubit.state.selectedTab, ReportsTab.sales);
    });

    test('loadReportData fetches daily closing summary when active tab is dailyClosing', () async {
      repo.dummyClosing = DailyClosingSummary(
        merchantId: merchantId,
        date: DateTime.now(),
        grossSales: const Money(15000),
        netSales: const Money(14000),
        totalDiscounts: const Money(1000),
        totalRefunds: Money.zero(),
        salesCount: 5,
        returnsCount: 0,
        averageInvoiceValue: const Money(2800),
        cashSales: const Money(14000),
        cardSales: Money.zero(),
        instaPaySales: Money.zero(),
        vodafoneCashSales: Money.zero(),
        creditSales: Money.zero(),
        totalExpenses: const Money(2000),
        expensesCount: 2,
        openingCash: const Money(10000),
        expectedCash: const Money(24000),
        actualCash: const Money(24000),
        cashVariance: Money.zero(),
        estimatedCostOfGoods: const Money(9000),
        estimatedGrossProfit: const Money(5000),
        netProfitAfterExpenses: const Money(3000),
      );

      await cubit.loadReportData(merchantId: merchantId, branchId: branchId);

      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.dailyClosing?.netSales.minorUnits, 14000);
      expect(cubit.state.dailyClosing?.salesCount, 5);
      expect(cubit.state.dailyClosing?.netProfitAfterExpenses.minorUnits, 3000);
    });

    test('changeDateFilter updates date range and reloads report data', () async {
      await cubit.changeDateFilter(
        ReportDateFilterType.yesterday,
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(cubit.state.dateRange.type, ReportDateFilterType.yesterday);
      expect(cubit.state.dailyClosing, isNotNull);
    });

    test('exportCurrentReportToCsv generates CSV and sets exportedCsv', () async {
      repo.dummyClosing = DailyClosingSummary.empty(
        merchantId: merchantId,
        date: DateTime.now(),
      );

      await cubit.loadReportData(merchantId: merchantId, branchId: branchId);
      final csv = cubit.exportCurrentReportToCsv();

      expect(csv, isNotNull);
      expect(csv?.startsWith('\uFEFF'), isTrue);
      expect(cubit.state.exportedCsv, equals(csv));
    });

    test('profit tab exports the loaded profit and loss figures', () async {
      final range = cubit.state.dateRange;
      repo.dummyProfit = ProfitLossReport.calculate(
        startDate: range.startInclusive,
        endDate: range.endExclusive,
        netSalesRevenue: const Money(8000),
        netTax: const Money(1120),
        costOfGoodsSold: const Money(3000),
        operatingExpenses: const Money(1500),
      );
      cubit.selectTab(ReportsTab.profit);
      await cubit.loadReportData(merchantId: merchantId, branchId: branchId);

      final csv = cubit.exportCurrentReportToCsv();
      expect(csv, contains('تقرير الأرباح والخسائر'));
      expect(csv, contains('صافي الربح,${repo.dummyProfit!.netProfit.formatted}'));
    });
  });
}
