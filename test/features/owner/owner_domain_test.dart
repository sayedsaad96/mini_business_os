import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';

void main() {
  group('Owner Domain Models Tests', () {
    test('DataFreshness formats labels correctly for live, relative time, and offline', () {
      final now = DateTime.now();
      final liveFreshness = DataFreshness.now();
      expect(liveFreshness.isLive, isTrue);
      expect(liveFreshness.isOnline, isTrue);
      expect(liveFreshness.label, contains('محدث الآن'));

      final threeMinsAgo = DataFreshness(
        lastSyncedAt: now.subtract(const Duration(minutes: 3)),
        isOnline: true,
      );
      expect(threeMinsAgo.label, contains('منذ 3 دقائق'));

      final offlineFreshness = DataFreshness.offline(
        lastSyncedAt: now.subtract(const Duration(hours: 1)),
      );
      expect(offlineFreshness.isOnline, isFalse);
      expect(offlineFreshness.label, contains('غير متصل'));
    });

    test('BranchPulseSummary holds per-branch operational snapshot', () {
      final summary = BranchPulseSummary(
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        salesToday: 450000, // 4,500.00 EGP
        salesCountToday: 18,
        activeCashierName: 'أحمد محمود',
        hasActiveShift: true,
        pendingApprovalsCount: 2,
        lastSyncAt: DateTime(2026, 9, 21, 10, 30),
        isOnline: true,
      );

      expect(summary.branchId, equals('b-01'));
      expect(summary.branchName, equals('فرع المعادي'));
      expect(summary.salesToday, equals(450000));
      expect(summary.salesCountToday, equals(18));
      expect(summary.activeCashierName, equals('أحمد محمود'));
      expect(summary.hasActiveShift, isTrue);
      expect(summary.pendingApprovalsCount, equals(2));
      expect(summary.isOnline, isTrue);
    });

    test('OwnerPulseMetrics aggregates overall merchant pulse', () {
      final metrics = OwnerPulseMetrics(
        totalSalesToday: 1200000,
        salesCountToday: 42,
        totalCollectionsToday: 950000,
        totalExpensesToday: 150000,
        totalReceivables: 3200000,
        totalPayables: 1800000,
        totalCashInDrawers: 800000,
        branchSummaries: [
          BranchPulseSummary(
            branchId: 'b-01',
            branchName: 'فرع المعادي',
            salesToday: 700000,
            salesCountToday: 25,
            activeCashierName: 'أحمد',
            hasActiveShift: true,
            pendingApprovalsCount: 1,
            isOnline: true,
          ),
          BranchPulseSummary(
            branchId: 'b-02',
            branchName: 'فرع مدينة نصر',
            salesToday: 500000,
            salesCountToday: 17,
            activeCashierName: 'محمد',
            hasActiveShift: true,
            pendingApprovalsCount: 0,
            isOnline: true,
          ),
        ],
        freshness: DataFreshness.now(),
      );

      expect(metrics.totalSalesToday, equals(1200000));
      expect(metrics.salesCountToday, equals(42));
      expect(metrics.totalReceivables, equals(3200000));
      expect(metrics.branchSummaries.length, equals(2));
      expect(metrics.freshness.isLive, isTrue);
    });

    test('DecisionItem detects sensitivity rules correctly', () {
      // 1. Routine small discount (<= 15% and <= 20,000 minor units) -> routine
      final routineDiscount = DecisionItem(
        id: 'dec-01',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-01',
        requesterName: 'علي الكاشير',
        category: DecisionCategory.discountOverride,
        title: 'خصم 5% على فاتورة',
        description: 'خصم ترويجي بقيمة 50 ج.م',
        requestedValue: 5000, // 50.00 EGP
        thresholdLimit: 0,
        percentage: 5.0,
        createdAt: DateTime.now(),
      );
      expect(routineDiscount.isSensitive, isFalse);

      // 2. Sensitive high discount (> 15% or > 200 EGP) -> sensitive
      final sensitiveDiscountPercent = DecisionItem(
        id: 'dec-02',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-01',
        requesterName: 'علي الكاشير',
        category: DecisionCategory.discountOverride,
        title: 'خصم 20% على فاتورة',
        description: 'خصم استثنائي',
        requestedValue: 10000,
        thresholdLimit: 0,
        percentage: 20.0, // > 15%
        createdAt: DateTime.now(),
      );
      expect(sensitiveDiscountPercent.isSensitive, isTrue);

      final sensitiveDiscountAmount = DecisionItem(
        id: 'dec-03',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-01',
        requesterName: 'علي الكاشير',
        category: DecisionCategory.discountOverride,
        title: 'خصم 250 ج.م',
        description: 'خصم قيمة نقدية',
        requestedValue: 25000, // 250.00 EGP > 20,000
        thresholdLimit: 0,
        createdAt: DateTime.now(),
      );
      expect(sensitiveDiscountAmount.isSensitive, isTrue);

      // 3. Sensitive credit limit override (> 3,000 EGP / 300,000 minor units)
      final sensitiveCredit = DecisionItem(
        id: 'dec-04',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-02',
        requesterName: 'سامي مدير الفرع',
        category: DecisionCategory.creditLimitOverride,
        title: 'بيع آجل فوق حد الائتمان',
        description: 'تجاوز حد الدين بمقدار 4,500 ج.م',
        requestedValue: 450000,
        thresholdLimit: 100000,
        createdAt: DateTime.now(),
      );
      expect(sensitiveCredit.isSensitive, isTrue);

      // 4. Sensitive large expense (> 1,000 EGP / 100,000 minor units)
      final sensitiveExpense = DecisionItem(
        id: 'dec-05',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-02',
        requesterName: 'سامي مدير الفرع',
        category: DecisionCategory.largeExpense,
        title: 'صيانة طارئة للمكيف',
        description: 'مصروف صيانة بقيمة 1,800 ج.م',
        requestedValue: 180000,
        thresholdLimit: 50000,
        createdAt: DateTime.now(),
      );
      expect(sensitiveExpense.isSensitive, isTrue);

      // 5. Sensitive return (> 1,500 EGP / 150,000 minor units)
      final sensitiveReturn = DecisionItem(
        id: 'dec-06',
        branchId: 'b-01',
        branchName: 'فرع المعادي',
        requesterId: 'u-01',
        requesterName: 'علي الكاشير',
        category: DecisionCategory.unusualReturn,
        title: 'مرتجع جهاز كهربائي',
        description: 'مرتجع بقيمة 2,200 ج.م',
        requestedValue: 220000,
        thresholdLimit: 50000,
        createdAt: DateTime.now(),
      );
      expect(sensitiveReturn.isSensitive, isTrue);
    });
  });
}
