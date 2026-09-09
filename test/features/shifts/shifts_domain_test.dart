import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/shifts/domain/models/cash_shift.dart';
import 'package:mini_business_os/features/shifts/domain/models/shift_summary.dart';

void main() {
  group('CashShift & ShiftSummary Domain Tests', () {
    test('CashShift correctly reflects open/closed status and deficit/surplus/balanced', () {
      final now = DateTime.now();
      final openShift = CashShift(
        id: 's-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        shiftNumber: 1,
        openedAt: now,
        openingCash: const Money(50000), // 500.00 EGP
        createdAt: now,
      );

      expect(openShift.isOpen, isTrue);
      expect(openShift.isClosed, isFalse);
      expect(openShift.isBalanced, isTrue);

      // Deficit shift: variance = -50.00 EGP (-5000 minor units)
      final deficitShift = openShift.copyWith(
        status: ShiftStatus.closed,
        closedAt: now.add(const Duration(hours: 8)),
        expectedCash: const Money(150000),
        actualCash: const Money(145000),
        variance: const Money(-5000),
      );

      expect(deficitShift.isOpen, isFalse);
      expect(deficitShift.isClosed, isTrue);
      expect(deficitShift.hasDeficit, isTrue);
      expect(deficitShift.hasSurplus, isFalse);
      expect(deficitShift.isBalanced, isFalse);

      // Surplus shift: variance = +20.00 EGP (+2000 minor units)
      final surplusShift = openShift.copyWith(
        status: ShiftStatus.closed,
        expectedCash: const Money(150000),
        actualCash: const Money(152000),
        variance: const Money(2000),
      );

      expect(surplusShift.hasSurplus, isTrue);
      expect(surplusShift.hasDeficit, isFalse);
    });

    test('ShiftSummary correctly calculates expected cash with zero floating-point error', () {
      // Opening: 1,000 EGP (100,000 minor units)
      // Cash Sales: 3,500 EGP (350,000 minor units)
      // Cash Collections (قبضت): 800 EGP (80,000 minor units)
      // Cash Disbursements (دفعت): 1,200 EGP (120,000 minor units)
      // Cash Expenses (صرفت): 450 EGP (45,000 minor units)
      // Cash Transfers In: 200 EGP (20,000 minor units)
      // Cash Transfers Out (bank deposit): 1,000 EGP (100,000 minor units)
      // Expected = 1000 + 3500 + 800 + 200 - 1200 - 450 - 1000 = 2,850 EGP (285,000 minor units)
      const summary = ShiftSummary(
        openingCash: Money(100000),
        cashSales: Money(350000),
        cashCollections: Money(80000),
        cashDisbursements: Money(120000),
        cashExpenses: Money(45000),
        cashTransfersIn: Money(20000),
        cashTransfersOut: Money(100000),
      );

      expect(summary.expectedCash.minorUnits, equals(285000));
      expect(summary.expectedCash.majorUnits, equals(2850.00));

      // Variance test: If physical count is 2,800 EGP -> -50 EGP variance (deficit)
      final variance1 = summary.calculateVariance(const Money(280000));
      expect(variance1.minorUnits, equals(-5000));

      // If physical count is 2,850 EGP -> 0 variance (matched)
      final variance2 = summary.calculateVariance(const Money(285000));
      expect(variance2.minorUnits, equals(0));

      // If physical count is 2,900 EGP -> +50 EGP variance (surplus)
      final variance3 = summary.calculateVariance(const Money(290000));
      expect(variance3.minorUnits, equals(5000));
    });
  });
}
