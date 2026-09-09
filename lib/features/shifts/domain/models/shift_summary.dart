import '../../../../core/money/money.dart';

/// Real-time mathematical financial breakdown of a cash drawer shift.
class ShiftSummary {
  final Money openingCash;
  final Money cashSales;
  final Money cashCollections;
  final Money cashDisbursements;
  final Money cashExpenses;
  final Money cashTransfersIn;
  final Money cashTransfersOut;

  const ShiftSummary({
    required this.openingCash,
    required this.cashSales,
    required this.cashCollections,
    required this.cashDisbursements,
    required this.cashExpenses,
    this.cashTransfersIn = const Money(0),
    this.cashTransfersOut = const Money(0),
  });

  /// Computed expected cash currently in the drawer:
  /// expected = opening + sales + collections - disbursements - expenses + transfersIn - transfersOut
  Money get expectedCash {
    final inflows = openingCash + cashSales + cashCollections + cashTransfersIn;
    final outflows = cashDisbursements + cashExpenses + cashTransfersOut;
    return inflows - outflows;
  }

  /// Calculates variance given an actual physical cash count:
  /// variance = actual - expected
  Money calculateVariance(Money actualCash) {
    return actualCash - expectedCash;
  }
}
