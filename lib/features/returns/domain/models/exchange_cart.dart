import '../../../../core/money/money.dart';
import '../../../sales/domain/models/sale_item.dart';
import 'exchange_settlement.dart';
import 'return_item_record.dart';

/// Calculation engine for product exchange ("استبدال صنف").
/// Combines returned items with replacement items and calculates the net difference.
class ExchangeCart {
  final List<ReturnItemRecord> returnedItems;
  final List<SaleItem> replacementItems;
  final Money sourceOutstanding;

  const ExchangeCart({
    this.returnedItems = const [],
    this.replacementItems = const [],
    this.sourceOutstanding = const Money(0),
  });

  /// Total value of items being returned by customer
  Money get returnSubtotal {
    return returnedItems.fold(
      const Money(0),
      (sum, item) => sum + item.totalAmount,
    );
  }

  Money get returnTax => returnedItems.fold(
    const Money(0), (sum, item) => sum + (item.taxAmount ?? const Money(0)),
  );
  Money get returnTotal => returnSubtotal + returnTax;

  /// Total value of new replacement items chosen by customer
  Money get replacementTotal {
    return replacementItems.fold(
      const Money(0),
      (sum, item) => sum + item.totalPrice,
    );
  }

  /// Net difference to settle:
  /// Positive (+) => Customer owes difference to store.
  /// Negative (-) => Store refunds difference to customer.
  /// Zero (0)     => Exact even exchange.
  ExchangeSettlement get _settlement => ExchangeSettlement(
    returnTotal: returnTotal,
    replacementTotal: replacementTotal,
    sourceOutstanding: sourceOutstanding,
  );

  Money get sourceDebtApplied => _settlement.sourceDebtApplied;
  Money get netDifference => _settlement.netDifference;

  /// Customer must pay the remaining delta
  bool get customerPaysDifference => netDifference.isPositive;

  /// Store must refund the delta to customer
  bool get storeRefundsDifference => netDifference.isNegative;

  /// Even swap with 0 monetary variance
  bool get isEvenExchange => netDifference.isZero;

  /// Absolute value of difference to display
  Money get absoluteDifference => netDifference.abs();

  ExchangeCart copyWith({
    List<ReturnItemRecord>? returnedItems,
    List<SaleItem>? replacementItems,
  }) {
    return ExchangeCart(
      returnedItems: returnedItems ?? this.returnedItems,
      replacementItems: replacementItems ?? this.replacementItems,
      sourceOutstanding: sourceOutstanding,
    );
  }
}
