import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

/// Immutable model summarizing a single day's business operations (Z-Report)
class DailyClosingSummary extends Equatable {
  final String merchantId;
  final String? branchId;
  final DateTime date;

  // Sales Volume
  final Money grossSales;
  final Money netSales;
  final Money netTax;
  final Money totalDiscounts;
  final Money salePriceCredits;
  final Money salePriceRefunds;
  final Money purchasePriceRefunds;
  final Money totalRefunds;
  final int salesCount;
  final int returnsCount;
  final Money averageInvoiceValue;

  // Payments Breakdown
  final Money netCollections;
  final Money cashSales;
  final Money cardSales;
  final Money instaPaySales;
  final Money vodafoneCashSales;
  final Money creditSales;

  // Expenses & Cash Out
  final Money totalExpenses;
  final int expensesCount;

  // Cash Drawer & Shifts Reconciliation
  final Money openingCash;
  final Money expectedCash;
  final Money actualCash;
  final Money cashVariance;

  // Profitability Estimates
  final Money estimatedCostOfGoods;
  final Money estimatedGrossProfit;
  final Money netProfitAfterExpenses;
  final bool hasEstimatedCosts;

  const DailyClosingSummary({
    required this.merchantId,
    this.branchId,
    required this.date,
    required this.grossSales,
    required this.netSales,
    this.netTax = const Money(0),
    required this.totalDiscounts,
    this.salePriceCredits = const Money(0),
    this.salePriceRefunds = const Money(0),
    this.purchasePriceRefunds = const Money(0),
    required this.totalRefunds,
    required this.salesCount,
    required this.returnsCount,
    required this.averageInvoiceValue,
    this.netCollections = const Money(0),
    required this.cashSales,
    required this.cardSales,
    required this.instaPaySales,
    required this.vodafoneCashSales,
    required this.creditSales,
    required this.totalExpenses,
    required this.expensesCount,
    required this.openingCash,
    required this.expectedCash,
    required this.actualCash,
    required this.cashVariance,
    required this.estimatedCostOfGoods,
    required this.estimatedGrossProfit,
    required this.netProfitAfterExpenses,
    this.hasEstimatedCosts = false,
  });

  factory DailyClosingSummary.empty({
    required String merchantId,
    String? branchId,
    required DateTime date,
  }) {
    return DailyClosingSummary(
      merchantId: merchantId,
      branchId: branchId,
      date: date,
      grossSales: Money.zero(),
      netSales: Money.zero(),
      totalDiscounts: Money.zero(),
      totalRefunds: Money.zero(),
      salesCount: 0,
      returnsCount: 0,
      averageInvoiceValue: Money.zero(),
      cashSales: Money.zero(),
      cardSales: Money.zero(),
      instaPaySales: Money.zero(),
      vodafoneCashSales: Money.zero(),
      creditSales: Money.zero(),
      totalExpenses: Money.zero(),
      expensesCount: 0,
      openingCash: Money.zero(),
      expectedCash: Money.zero(),
      actualCash: Money.zero(),
      cashVariance: Money.zero(),
      estimatedCostOfGoods: Money.zero(),
      estimatedGrossProfit: Money.zero(),
      netProfitAfterExpenses: Money.zero(),
    );
  }

  @override
  List<Object?> get props => [
        merchantId,
        branchId,
        date,
        grossSales,
        netSales,
        netTax,
        totalDiscounts,
        salePriceCredits,
        salePriceRefunds,
        purchasePriceRefunds,
        totalRefunds,
        salesCount,
        returnsCount,
        averageInvoiceValue,
        netCollections,
        cashSales,
        cardSales,
        instaPaySales,
        vodafoneCashSales,
        creditSales,
        totalExpenses,
        expensesCount,
        openingCash,
        expectedCash,
        actualCash,
        cashVariance,
        estimatedCostOfGoods,
        estimatedGrossProfit,
        netProfitAfterExpenses,
        hasEstimatedCosts,
      ];
}
