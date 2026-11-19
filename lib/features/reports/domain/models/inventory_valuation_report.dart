import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

class LowStockAlertItem extends Equatable {
  final String productId;
  final String name;
  final Quantity currentStock;
  final Quantity reorderLevel;
  final String unitName;
  final Money costPrice;
  final Money retailPrice;

  const LowStockAlertItem({
    required this.productId,
    required this.name,
    required this.currentStock,
    required this.reorderLevel,
    required this.unitName,
    required this.costPrice,
    required this.retailPrice,
  });

  bool get isOutOfStock => currentStock.isZero || currentStock.isNegative;

  @override
  List<Object?> get props => [
        productId,
        name,
        currentStock,
        reorderLevel,
        unitName,
        costPrice,
        retailPrice,
      ];
}

class InventoryValuationReport extends Equatable {
  final Money totalCostValue;
  final Money totalRetailValue;
  final Money potentialGrossProfit;
  final bool hasEstimatedValuation;
  final int totalUniqueProducts;
  final int lowStockCount;
  final int outOfStockCount;
  final List<LowStockAlertItem> lowStockItems;

  const InventoryValuationReport({
    required this.totalCostValue,
    required this.totalRetailValue,
    required this.potentialGrossProfit,
    this.hasEstimatedValuation = false,
    required this.totalUniqueProducts,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.lowStockItems,
  });

  factory InventoryValuationReport.empty() {
    return InventoryValuationReport(
      totalCostValue: Money.zero(),
      totalRetailValue: Money.zero(),
      potentialGrossProfit: Money.zero(),
      totalUniqueProducts: 0,
      lowStockCount: 0,
      outOfStockCount: 0,
      lowStockItems: const [],
    );
  }

  @override
  List<Object?> get props => [
        totalCostValue,
        totalRetailValue,
        potentialGrossProfit,
        hasEstimatedValuation,
        totalUniqueProducts,
        lowStockCount,
        outOfStockCount,
        lowStockItems,
      ];
}
