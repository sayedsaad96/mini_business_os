import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

import '../../../inventory/domain/models/roll.dart';

class SaleItem {
  final RollSelection? rollSelection;
  final String id;
  final String saleId;
  final String productId;
  final String productName;
  final String? productBarcode;
  final String unitId;
  final String unitName;
  final Quantity quantity;
  final int baseUnitMultiplier;
  final Money unitPrice;
  final Money costPriceSnapshot;
  final Money discountAmount;
  final Money totalPrice;

  /// Null for invoices posted before invoice discounts were stored per line.
  final Money? invoiceDiscountShare;

  /// Null when the original invoice has no reliable tax allocation for this line.
  final Money? lineTaxAmount;
  final InvoiceTaxRule? taxRule;
  final Money? lineNetAmount;
  final DateTime createdAt;

  const SaleItem({
    required this.id,
    this.rollSelection,
    required this.saleId,
    required this.productId,
    required this.productName,
    this.productBarcode,
    required this.unitId,
    required this.unitName,
    required this.quantity,
    this.baseUnitMultiplier = 1,
    required this.unitPrice,
    this.costPriceSnapshot = const Money(0),
    this.discountAmount = const Money(0),
    required this.totalPrice,
    this.invoiceDiscountShare,
    this.lineTaxAmount,
    this.taxRule,
    this.lineNetAmount,
    required this.createdAt,
  });

  Quantity get totalBaseQuantity {
    return Quantity(
      quantity.rawValue * baseUnitMultiplier,
      scale: quantity.scale,
    );
  }
}
