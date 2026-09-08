import 'dart:math';
import 'package:equatable/equatable.dart';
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
  }) {
    final incomingBaseQty = totalBaseQuantity;
    if (incomingBaseQty.rawValue <= 0) return existingAverageCost;

    if (existingQuantity.rawValue <= 0) {
      final costPerBaseUnit = (totalCost.minorUnits * incomingBaseQty.scale) ~/ incomingBaseQty.rawValue;
      return Money(costPerBaseUnit, currency: totalCost.currency);
    }

    final commonScale = max(existingQuantity.scale, incomingBaseQty.scale);
    final existingConverted = existingQuantity.convertToScale(commonScale);
    final incomingConverted = incomingBaseQty.convertToScale(commonScale);

    final existingValue = (existingConverted.rawValue * existingAverageCost.minorUnits) ~/ commonScale;
    final totalValue = existingValue + totalCost.minorUnits;
    final totalQty = existingConverted.rawValue + incomingConverted.rawValue;

    final recalculatedCost = (totalValue * commonScale) ~/ totalQty;
    return Money(recalculatedCost, currency: totalCost.currency);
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
        previousAverageCost,
        newAverageCost,
        createdAt,
      ];
}
