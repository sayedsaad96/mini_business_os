import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../models/bill_of_material.dart';

class BomCostCalculator {
  const BomCostCalculator._();

  /// Computes exact batch and unit standard cost using [StockValuation]
  /// accounting units to avoid floating-point rounding drift.
  static BomCostEstimate estimate(
    BillOfMaterial bom, {
    required Currency currency,
    Map<String, Money>? unitCostOverrides,
  }) {
    var baseValue = BigInt.zero;
    var effectiveValue = BigInt.zero;

    for (final item in bom.items) {
      final unitCostMinor =
          unitCostOverrides?[item.materialProductId]?.minorUnits ??
          item.materialUnitCost?.minorUnits ??
          0;
      if (unitCostMinor <= 0) continue;
      baseValue += StockValuation.valueAtUnitCost(item.quantity, unitCostMinor);
      effectiveValue += StockValuation.valueAtUnitCost(
        item.effectiveQuantity,
        unitCostMinor,
      );
    }

    final lineWasteValue = effectiveValue - baseValue;
    final headerWasteValue = bom.expectedWasteBps > 0
        ? StockValuation.roundRatio(
            effectiveValue * BigInt.from(bom.expectedWasteBps),
            BigInt.from(10000),
          )
        : BigInt.zero;
    final totalWasteValue = lineWasteValue + headerWasteValue;
    final overheadValue = StockValuation.fromMinorUnits(
      bom.standardOverhead.minorUnits,
    );
    final totalBatchValue = baseValue + totalWasteValue + overheadValue;

    final unitStandardCost = bom.outputQuantity.isPositive
        ? Money(
            StockValuation.unitCostMinor(
              totalBatchValue,
              BigInt.from(bom.outputQuantity.rawValue),
              bom.outputQuantity.scale,
            ),
            currency: currency,
          )
        : Money.zero(currency: currency);

    final sellingPrice = bom.outputSellingPrice == null
        ? null
        : Money(bom.outputSellingPrice!.minorUnits, currency: currency);
    Money? margin;
    double? marginPercent;
    if (sellingPrice != null) {
      margin = Money(
        sellingPrice.minorUnits - unitStandardCost.minorUnits,
        currency: currency,
      );
      if (sellingPrice.minorUnits > 0) {
        marginPercent = (margin.minorUnits * 100.0) / sellingPrice.minorUnits;
      }
    }

    return BomCostEstimate(
      bomId: bom.id,
      materialsCost: Money(
        StockValuation.toMinorUnits(baseValue),
        currency: currency,
      ),
      wasteCost: Money(
        StockValuation.toMinorUnits(totalWasteValue),
        currency: currency,
      ),
      overheadCost: Money(
        StockValuation.toMinorUnits(overheadValue),
        currency: currency,
      ),
      totalBatchCost: Money(
        StockValuation.toMinorUnits(totalBatchValue),
        currency: currency,
      ),
      unitStandardCost: unitStandardCost,
      outputSellingPrice: sellingPrice,
      estimatedUnitMargin: margin,
      estimatedMarginPercent: marginPercent,
    );
  }

  /// Detects direct or transitive circular dependencies in a BOM graph.
  ///
  /// [existingBomGraph] maps each output product ID to the set of material
  /// product IDs it depends on.
  static bool hasCircularDependency({
    required String outputProductId,
    required Iterable<String> directMaterialIds,
    required Map<String, Set<String>> existingBomGraph,
  }) {
    final stack = <String>[];
    for (final materialId in directMaterialIds) {
      if (materialId == outputProductId) return true;
      stack.add(materialId);
    }

    final visited = <String>{};
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (!visited.add(current)) continue;
      final children = existingBomGraph[current];
      if (children == null) continue;
      for (final child in children) {
        if (child == outputProductId) return true;
        if (!visited.contains(child)) {
          stack.add(child);
        }
      }
    }
    return false;
  }
}
