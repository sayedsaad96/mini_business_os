import '../../../../core/money/money.dart';

/// Real-time mathematical financial breakdown of a cash drawer shift.
class ShiftSummary {
  final Money openingCash;
  final Money cashSales;
  final Money cashCollections;
  final Money cashDisbursements;
  final Money cashExpenses;
  final Money cashRefunds;
  final Money cashSupplierRefunds;
  final Money cashTransfersIn;
  final Money cashTransfersOut;

  const ShiftSummary({
    required this.openingCash,
    required this.cashSales,
    required this.cashCollections,
    required this.cashDisbursements,
    required this.cashExpenses,
    this.cashRefunds = const Money(0),
    this.cashSupplierRefunds = const Money(0),
    this.cashTransfersIn = const Money(0),
    this.cashTransfersOut = const Money(0),
  });

  /// Computed expected cash currently in the drawer:
  /// Includes sales, collections, refunds, expenses, disbursements and transfers.
  Money get expectedCash {
    final inflows =
        openingCash +
        cashSales +
        cashCollections +
        cashSupplierRefunds +
        cashTransfersIn;
    final outflows =
        cashDisbursements + cashExpenses + cashRefunds + cashTransfersOut;
    return inflows - outflows;
  }

  /// Calculates variance given an actual physical cash count:
  /// variance = actual - expected
  Money calculateVariance(Money actualCash) {
    return actualCash - expectedCash;
  }
}
