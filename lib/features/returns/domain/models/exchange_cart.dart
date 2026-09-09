import '../../../../core/money/money.dart';
import '../../../sales/domain/models/sale_item.dart';
import 'return_item_record.dart';

/// Calculation engine for product exchange ("استبدال صنف").
/// Combines returned items with replacement items and calculates the net difference.
class ExchangeCart {
  final List<ReturnItemRecord> returnedItems;
  final List<SaleItem> replacementItems;

  const ExchangeCart({
    this.returnedItems = const [],
    this.replacementItems = const [],
  });

  /// Total value of items being returned by customer
  Money get returnTotal {
    return returnedItems.fold(
      const Money(0),
      (sum, item) => sum + item.totalAmount,
    );
  }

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
  Money get netDifference {
    return replacementTotal - returnTotal;
  }

  /// Customer must pay the remaining delta
  bool get customerPaysDifference => replacementTotal.minorUnits > returnTotal.minorUnits;

  /// Store must refund the delta to customer
  bool get storeRefundsDifference => replacementTotal.minorUnits < returnTotal.minorUnits;

  /// Even swap with 0 monetary variance
  bool get isEvenExchange => replacementTotal.minorUnits == returnTotal.minorUnits;

  /// Absolute value of difference to display
  Money get absoluteDifference {
    final diff = netDifference.minorUnits.abs();
    return Money(diff);
  }

  ExchangeCart copyWith({
    List<ReturnItemRecord>? returnedItems,
    List<SaleItem>? replacementItems,
  }) {
    return ExchangeCart(
      returnedItems: returnedItems ?? this.returnedItems,
      replacementItems: replacementItems ?? this.replacementItems,
    );
  }
}
