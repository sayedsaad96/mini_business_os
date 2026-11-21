import 'package:equatable/equatable.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

class PurchaseItem extends Equatable {
  final String id;
  final String purchaseId;
  final String productId;
  final String productName;
  final String unitId;
  final String unitName;
  final Quantity quantity;
  final int baseUnitMultiplier;
  final Money unitCost;
  final Money discountAmount;
  final Money totalCost;

  /// Null for invoices posted before invoice discounts were stored per line.
  final Money? invoiceDiscountShare;

  /// Null when the original invoice has no reliable tax allocation for this line.
  final Money? lineTaxAmount;
  final InvoiceTaxRule? taxRule;
  final Money? lineNetAmount;
  final Money previousAverageCost;
  final Money newAverageCost;
  final DateTime createdAt;

  const PurchaseItem({
    required this.id,
    required this.purchaseId,
    required this.productId,
    required this.productName,
    required this.unitId,
    required this.unitName,
    required this.quantity,
    this.baseUnitMultiplier = 1,
    required this.unitCost,
    this.discountAmount = const Money(0),
    required this.totalCost,
    this.invoiceDiscountShare,
    this.lineTaxAmount,
    this.taxRule,
    this.lineNetAmount,
    this.previousAverageCost = const Money(0),
    this.newAverageCost = const Money(0),
    required this.createdAt,
  });

  Quantity get totalBaseQuantity {
    return Quantity(
      quantity.rawValue * baseUnitMultiplier,
      scale: quantity.scale,
    );
  }

  /// Computes Moving Weighted Average (MWA) unit cost without floating-point drift.
  Money calculateMovingWeightedAverage({
    required Quantity existingQuantity,
    required Money existingAverageCost,
    Quantity? incomingBaseQuantity,
    Money? capitalizedCost,
  }) {
    final incomingBaseQty = incomingBaseQuantity ?? totalBaseQuantity;
    if (incomingBaseQty.rawValue <= 0) return existingAverageCost;

    final incomingScale = BigInt.from(incomingBaseQty.scale);
    final existingScale = BigInt.from(existingQuantity.scale);
    final existingUnits = existingQuantity.isPositive
        ? BigInt.from(existingQuantity.rawValue) * incomingScale
        : BigInt.zero;
    final incomingUnits = BigInt.from(incomingBaseQty.rawValue) * existingScale;
    final value = existingUnits * BigInt.from(existingAverageCost.minorUnits) +
        BigInt.from((capitalizedCost ?? totalCost).minorUnits) * existingScale * incomingScale;
    final averageCost = value ~/ (existingUnits + incomingUnits);
    final minorUnits = averageCost.toInt();
    if (BigInt.from(minorUnits) != averageCost) {
      throw RangeError('Inventory cost exceeds the signed integer range');
    }

    return Money(minorUnits, currency: totalCost.currency);
  }

  @override
  List<Object?> get props => [
        id,
        purchaseId,
        productId,
        productName,
        unitId,
        unitName,
        quantity,
        baseUnitMultiplier,
        unitCost,
        discountAmount,
        totalCost,
        invoiceDiscountShare,
        lineTaxAmount,
        taxRule?.mode,
        taxRule?.rateBasisPoints,
        lineNetAmount,
        previousAverageCost,
        newAverageCost,
        createdAt,
      ];
}
