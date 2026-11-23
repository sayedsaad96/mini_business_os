import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/inventory_valuation_report.dart';
import 'package:mini_business_os/features/reports/domain/models/profit_loss_report.dart';
import 'package:mini_business_os/features/reports/domain/models/report_date_filter.dart';

void main() {
  group('Reports Domain Models Unit Tests', () {
    test('ReportDateRange calculates accurate bounds across presets', () {
      final fixedNow = DateTime(2026, 9, 10, 14, 30);

      // Today
      final todayRange = ReportDateRange.fromType(ReportDateFilterType.today, nowOverride: fixedNow);
      expect(todayRange.startInclusive, DateTime(2026, 9, 10, 0, 0, 0));
      expect(todayRange.endExclusive, DateTime(2026, 9, 11));
      expect(todayRange.type.arabicName, 'اليوم');

      // Yesterday
      final yesterdayRange = ReportDateRange.fromType(ReportDateFilterType.yesterday, nowOverride: fixedNow);
      expect(yesterdayRange.startInclusive, DateTime(2026, 9, 9, 0, 0, 0));
      expect(yesterdayRange.endExclusive, DateTime(2026, 9, 10));

      // This Month
      final thisMonthRange = ReportDateRange.fromType(ReportDateFilterType.thisMonth, nowOverride: fixedNow);
      expect(thisMonthRange.startInclusive, DateTime(2026, 9, 1, 0, 0, 0));
      expect(thisMonthRange.endExclusive, DateTime(2026, 9, 11));
    });

    test('custom dates include the whole final calendar day', () {
      final range = ReportDateRange.fromType(
        ReportDateFilterType.custom,
        customStart: DateTime.utc(2024, 2, 28),
        customEnd: DateTime.utc(2024, 2, 29),
      );
      expect(range.startInclusive, DateTime.utc(2024, 2, 28));
      expect(range.endExclusive, DateTime.utc(2024, 3, 1));
    });

    test('branch calendar boundaries follow daylight saving and a shared instant', () {
      final instant = DateTime.utc(2026, 3, 8, 4, 30);
      final cairo = ReportDateRange.fromType(
        ReportDateFilterType.today,
        nowOverride: instant,
        businessTimeZoneId: 'Africa/Cairo',
      );
      final newYork = ReportDateRange.fromType(
        ReportDateFilterType.today,
        nowOverride: instant,
        businessTimeZoneId: 'America/New_York',
      );
      expect(cairo.lastDay, DateTime.utc(2026, 3, 8));
      expect(newYork.lastDay, DateTime.utc(2026, 3, 7));

      final springForward = ReportDateRange.fromType(
        ReportDateFilterType.custom,
        customStart: DateTime(2026, 3, 8),
        customEnd: DateTime(2026, 3, 8),
        businessTimeZoneId: 'America/New_York',
      );
      expect(springForward.startInclusive, DateTime.utc(2026, 3, 8, 5));
      expect(springForward.endExclusive, DateTime.utc(2026, 3, 9, 4));
      expect(springForward.lastDay, DateTime.utc(2026, 3, 8));
    });

    test('ProfitLossReport.calculate computes gross and net profit without floating point errors', () {
      final start = DateTime(2026, 9, 1);
      final end = DateTime(2026, 9, 10);

      // Revenue: 10,000 EGP (1,000,000 cents)
      // COGS: 7,000 EGP (700,000 cents)
      // Expenses: 1,500 EGP (150,000 cents)
      final report = ProfitLossReport.calculate(
        startDate: start,
        endDate: end,
        netSalesRevenue: const Money(1000000),
        costOfGoodsSold: const Money(700000),
        operatingExpenses: const Money(150000),
      );

      // Gross profit = 10,000 - 7,000 = 3,000 EGP (300,000 cents)
      expect(report.grossProfit.minorUnits, 300000);
      expect(report.grossMarginPercent, 30.0);

      // Net profit = 3,000 - 1,500 = 1,500 EGP (150,000 cents)
      expect(report.netProfit.minorUnits, 150000);
      expect(report.netMarginPercent, 15.0);
    });

    test('LowStockAlertItem identifies out of stock and low stock thresholds', () {
      const lowStock = LowStockAlertItem(
        productId: 'p-1',
        name: 'سكر أبيض 1 كجم',
        currentStock: Quantity(3, scale: 1),
        reorderLevel: Quantity(10, scale: 1),
        unitName: 'كيس',
        costPrice: Money(2500),
        retailPrice: Money(3200),
      );

      expect(lowStock.isOutOfStock, isFalse);

      const outOfStock = LowStockAlertItem(
        productId: 'p-2',
        name: 'زيت ذرة 1 لتر',
        currentStock: Quantity(0, scale: 1),
        reorderLevel: Quantity(5, scale: 1),
        unitName: 'زجاجة',
        costPrice: Money(6500),
        retailPrice: Money(8000),
      );

      expect(outOfStock.isOutOfStock, isTrue);
    });

    test('DailyClosingSummary.empty initializes zeroed financial metrics', () {
      final summary = DailyClosingSummary.empty(
        merchantId: 'm-1',
        date: DateTime(2026, 9, 10),
      );

      expect(summary.netSales.minorUnits, 0);
      expect(summary.salesCount, 0);
      expect(summary.totalExpenses.minorUnits, 0);
      expect(summary.estimatedGrossProfit.minorUnits, 0);
    });
  });
}
