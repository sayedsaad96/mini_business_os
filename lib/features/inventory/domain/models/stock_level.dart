import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';

class StockLevel extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final String productId;
  final String? productName;
  final Quantity currentQuantity;
  final Money averageCost;
  final Money lastCost;
  final BigInt? inventoryValue;
  final bool needsValuationReview;
  final bool needsCatalogReview;
  final DateTime updatedAt;

  const StockLevel({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.productId,
    this.productName,
    required this.currentQuantity,
    required this.averageCost,
    required this.lastCost,
    this.inventoryValue,
    this.needsValuationReview = false,
    this.needsCatalogReview = false,
    required this.updatedAt,
  });

  /// Legacy positions retain the old display estimate until reviewed.
  BigInt get displayInventoryValue => inventoryValue ??
      (currentQuantity.isPositive && averageCost.isPositive
          ? StockValuation.valueAtUnitCost(currentQuantity, averageCost.minorUnits)
          : BigInt.zero);

  Money get totalValuation => Money(StockValuation.toMinorUnits(displayInventoryValue),
      currency: averageCost.currency);

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        productId,
        productName,
        currentQuantity,
        averageCost,
        lastCost,
        inventoryValue,
        needsValuationReview,
        needsCatalogReview,
        updatedAt,
      ];
}
