import '../quantity/stock_valuation.dart';

/// Allocates invoice charges in minor units using the order used at posting.
List<({int discountShare, int? taxAmount})> calculateInvoiceLineAmounts({
  required List<int> lineSubtotals,
  required int invoiceDiscount,
  required int invoiceTax,
}) {
  if (invoiceDiscount < 0 ||
      invoiceTax < 0 ||
      lineSubtotals.any((amount) => amount < 0)) {
    throw ArgumentError('Invoice line amounts must be nonnegative');
  }
  final subtotal = lineSubtotals.fold(
    BigInt.zero,
    (sum, amount) => sum + BigInt.from(amount),
  );
  final discount = BigInt.from(invoiceDiscount);
  if (discount > subtotal) {
    throw ArgumentError('Invoice discount exceeds the subtotal of its lines');
  }

  // A header-only tax is attributable when it is zero or has one source line.
  final lineTax = invoiceTax == 0 || lineSubtotals.length == 1
      ? invoiceTax
      : null;
  var cumulativeSubtotal = BigInt.zero;
  var previousDiscount = BigInt.zero;
  final result = <({int discountShare, int? taxAmount})>[];
  for (final amount in lineSubtotals) {
    cumulativeSubtotal += BigInt.from(amount);
    final cumulativeDiscount = discount == BigInt.zero
        ? BigInt.zero
        : StockValuation.roundRatio(discount * cumulativeSubtotal, subtotal);
    final share = (cumulativeDiscount - previousDiscount).toInt();
    result.add((discountShare: share, taxAmount: lineTax));
    previousDiscount = cumulativeDiscount;
  }
  return result;
}
