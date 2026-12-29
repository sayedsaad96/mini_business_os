import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';

class SourceReturnPricing {
  const SourceReturnPricing({
    required this.originalQuantity,
    required this.returnedQuantity,
    required this.originalSubtotal,
    required this.originalTax,
  });

  final Quantity originalQuantity, returnedQuantity;
  final Money originalSubtotal, originalTax;

  Quantity get availableQuantity => Quantity(
    originalQuantity.rawValue - returnedQuantity.rawValue,
    scale: originalQuantity.scale,
  );

  ({Money subtotal, Money taxAmount}) quote(Quantity quantity) {
    final raw = quantity.rescaleExact(originalQuantity.scale).rawValue;
    if (raw <= 0 || raw > availableQuantity.rawValue) {
      throw StateError(
        l10n(
          'كمية المرتجع تتجاوز الكمية المتبقية في البند الأصلي',
          'Return quantity exceeds the remaining quantity on the original line',
        ),
      );
    }
    final before = cumulativeAmounts(returnedQuantity.rawValue);
    final after = cumulativeAmounts(returnedQuantity.rawValue + raw);
    return (
      subtotal: after.subtotal - before.subtotal,
      taxAmount: after.taxAmount - before.taxAmount,
    );
  }

  ({Money subtotal, Money taxAmount}) cumulativeAmounts(int returnedRaw) {
    final sold = BigInt.from(originalQuantity.rawValue);
    final returned = BigInt.from(returnedRaw);
    Money portion(Money amount) => Money(
      StockValuation.roundRatio(
        BigInt.from(amount.minorUnits) * returned,
        sold,
      ).toInt(),
      currency: amount.currency,
    );
    return (
      subtotal: portion(originalSubtotal),
      taxAmount: portion(originalTax),
    );
  }
}
