import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';

class ProfitLossReport extends Equatable {
  final DateTime startDate;
  final DateTime endDate;
  final String? businessTimeZoneId;

  final Money netSalesRevenue;
  final Money netTax;
  final Money costOfGoodsSold;
  final bool hasEstimatedCosts;
  final Money purchasePriceCostCredit;
  final Money returnedPurchasePriceCostCredit;
  final Money grossProfit;
  final Money operatingExpenses;
  final Money netProfit;

  final double grossMarginPercent;
  final double netMarginPercent;

  const ProfitLossReport({
    required this.startDate,
    required this.endDate,
    this.businessTimeZoneId,
    required this.netSalesRevenue,
    this.netTax = const Money(0),
    required this.costOfGoodsSold,
    this.hasEstimatedCosts = false,
    this.purchasePriceCostCredit = const Money(0),
    this.returnedPurchasePriceCostCredit = const Money(0),
    required this.grossProfit,
    required this.operatingExpenses,
    required this.netProfit,
    required this.grossMarginPercent,
    required this.netMarginPercent,
  });

  factory ProfitLossReport.calculate({
    required DateTime startDate,
    required DateTime endDate,
    String? businessTimeZoneId,
    required Money netSalesRevenue,
    Money netTax = const Money(0),
    required Money costOfGoodsSold,
    bool hasEstimatedCosts = false,
    Money purchasePriceCostCredit = const Money(0),
    Money returnedPurchasePriceCostCredit = const Money(0),
    required Money operatingExpenses,
  }) {
    final grossProfit = Money(
      netSalesRevenue.minorUnits -
          costOfGoodsSold.minorUnits +
          purchasePriceCostCredit.minorUnits -
          returnedPurchasePriceCostCredit.minorUnits,
      currency: netSalesRevenue.currency,
    );
    final netProfit = Money(
      grossProfit.minorUnits - operatingExpenses.minorUnits,
      currency: grossProfit.currency,
    );

    final grossMargin = netSalesRevenue.minorUnits > 0
        ? (grossProfit.minorUnits / netSalesRevenue.minorUnits) * 100
        : 0.0;

    final netMargin = netSalesRevenue.minorUnits > 0
        ? (netProfit.minorUnits / netSalesRevenue.minorUnits) * 100
        : 0.0;

    return ProfitLossReport(
      startDate: startDate,
      endDate: endDate,
      businessTimeZoneId: businessTimeZoneId,
      netSalesRevenue: netSalesRevenue,
      netTax: netTax,
      costOfGoodsSold: costOfGoodsSold,
      hasEstimatedCosts: hasEstimatedCosts,
      purchasePriceCostCredit: purchasePriceCostCredit,
      returnedPurchasePriceCostCredit: returnedPurchasePriceCostCredit,
      grossProfit: grossProfit,
      operatingExpenses: operatingExpenses,
      netProfit: netProfit,
      grossMarginPercent: grossMargin,
      netMarginPercent: netMargin,
    );
  }

  factory ProfitLossReport.empty({
    required DateTime startDate,
    required DateTime endDate,
  }) {
    return ProfitLossReport(
      startDate: startDate,
      endDate: endDate,
      netSalesRevenue: Money.zero(),
      costOfGoodsSold: Money.zero(),
      grossProfit: Money.zero(),
      operatingExpenses: Money.zero(),
      netProfit: Money.zero(),
      grossMarginPercent: 0.0,
      netMarginPercent: 0.0,
    );
  }

  @override
  List<Object?> get props => [
    startDate,
    endDate,
    businessTimeZoneId,
    netSalesRevenue,
    netTax,
    costOfGoodsSold,
    hasEstimatedCosts,
    purchasePriceCostCredit,
    returnedPurchasePriceCostCredit,
    grossProfit,
    operatingExpenses,
    netProfit,
    grossMarginPercent,
    netMarginPercent,
  ];
}
