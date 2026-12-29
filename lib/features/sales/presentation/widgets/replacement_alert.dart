import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/money/invoice_line_amounts.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../products/domain/services/replacement_pricing.dart';
import '../../domain/models/cart.dart';

/// Cache the advisory lookup while the cashier enters payment details.
class ReplacementAlert extends StatefulWidget {
  const ReplacementAlert({super.key, required this.scope, required this.cart});
  final CommercialScope scope;
  final Cart cart;
  @override
  State<ReplacementAlert> createState() => _AlertState();
}

class _AlertState extends State<ReplacementAlert> {
  late Future<bool> _review = check();
  @override
  void didUpdateWidget(ReplacementAlert oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope != widget.scope || oldWidget.cart != widget.cart) {
      _review = check();
    }
  }

  Future<bool> check() async {
    final prices = <String, int>{};
    final items = widget.cart.items;
    final shares = calculateInvoiceLineAmounts(
      lineSubtotals: [for (final item in items) item.netTotal.minorUnits],
      invoiceDiscount: widget.cart.invoiceDiscount.minorUnits,
      invoiceTax: 0,
    );
    for (final (i, item) in items.indexed) {
      if (item.quantity.rawValue <= 0 || item.baseUnitMultiplier <= 0) {
        continue;
      }
      final net = InvoiceTaxLine(
        unitPrice: item.unitPrice.minorUnits,
        quotedSubtotal: item.netTotal.minorUnits,
        rule: item.taxRule,
      ).calculate(shares[i].discountShare).netAmount;
      final unit =
          (BigInt.from(net) *
                  BigInt.from(item.quantity.scale) ~/
                  (BigInt.from(item.quantity.rawValue) *
                      BigInt.from(item.baseUnitMultiplier)))
              .toInt();
      final previous = prices[item.product.id];
      if (previous == null || unit < previous) {
        prices[item.product.id] = unit;
      }
    }
    return ReplacementPricing(widget.scope).needsReview(prices);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _review,
    builder: (context, result) =>
        result.data == true && result.connectionState == ConnectionState.done
        ? Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              context.tr(
                'يرجى مراجعة سعر أحد الأصناف مع المسؤول.',
                'Please ask a manager to review an item price.',
              ),
              key: const Key('replacement-price-review-alert'),
            ),
          )
        : const SizedBox.shrink(),
  );
}
