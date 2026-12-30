import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';

class BomItem extends Equatable {
  const BomItem({
    required this.id,
    required this.bomId,
    required this.materialProductId,
    this.materialProductName,
    required this.unitId,
    this.unitSymbol,
    required this.quantity,
    this.wasteAllowanceBps = 0,
    this.notes,
    this.materialUnitCost,
  });

  final String id;
  final String bomId;
  final String materialProductId;
  final String? materialProductName;
  final String unitId;
  final String? unitSymbol;
  final Quantity quantity;
  final int wasteAllowanceBps;
  final String? notes;
  final Money? materialUnitCost;

  /// Required material quantity after applying line-level waste allowance.
  Quantity get effectiveQuantity {
    if (wasteAllowanceBps <= 0) return quantity;
    final adjustedRaw = StockValuation.roundRatio(
      BigInt.from(quantity.rawValue) * BigInt.from(10000 + wasteAllowanceBps),
      BigInt.from(10000),
    );
    return Quantity(adjustedRaw.toInt(), scale: quantity.scale);
  }

  /// Estimated line cost using [materialUnitCost] and [effectiveQuantity].
  Money? get estimatedLineCost {
    final unitCost = materialUnitCost;
    if (unitCost == null) return null;
    final value = StockValuation.valueAtUnitCost(
      effectiveQuantity,
      unitCost.minorUnits,
    );
    return Money(StockValuation.toMinorUnits(value), currency: unitCost.currency);
  }

  BomItem copyWith({
    String? id,
    String? bomId,
    String? materialProductId,
    String? materialProductName,
    String? unitId,
    String? unitSymbol,
    Quantity? quantity,
    int? wasteAllowanceBps,
    String? notes,
    Money? materialUnitCost,
  }) => BomItem(
    id: id ?? this.id,
    bomId: bomId ?? this.bomId,
    materialProductId: materialProductId ?? this.materialProductId,
    materialProductName: materialProductName ?? this.materialProductName,
    unitId: unitId ?? this.unitId,
    unitSymbol: unitSymbol ?? this.unitSymbol,
    quantity: quantity ?? this.quantity,
    wasteAllowanceBps: wasteAllowanceBps ?? this.wasteAllowanceBps,
    notes: notes ?? this.notes,
    materialUnitCost: materialUnitCost ?? this.materialUnitCost,
  );

  @override
  List<Object?> get props => [
    id,
    bomId,
    materialProductId,
    materialProductName,
    unitId,
    unitSymbol,
    quantity,
    wasteAllowanceBps,
    notes,
    materialUnitCost,
  ];
}

class BillOfMaterial extends Equatable {
  const BillOfMaterial({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.outputProductId,
    this.outputProductName,
    required this.outputUnitId,
    this.outputUnitSymbol,
    required this.outputQuantity,
    this.version = 1,
    required this.name,
    this.expectedWasteBps = 0,
    required this.standardOverhead,
    this.isActive = true,
    this.notes,
    this.items = const [],
    this.outputSellingPrice,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String merchantId;
  final String branchId;
  final String outputProductId;
  final String? outputProductName;
  final String outputUnitId;
  final String? outputUnitSymbol;
  final Quantity outputQuantity;
  final int version;
  final String name;
  final int expectedWasteBps;
  final Money standardOverhead;
  final bool isActive;
  final String? notes;
  final List<BomItem> items;
  final Money? outputSellingPrice;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  BillOfMaterial copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? outputProductId,
    String? outputProductName,
    String? outputUnitId,
    String? outputUnitSymbol,
    Quantity? outputQuantity,
    int? version,
    String? name,
    int? expectedWasteBps,
    Money? standardOverhead,
    bool? isActive,
    String? notes,
    List<BomItem>? items,
    Money? outputSellingPrice,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => BillOfMaterial(
    id: id ?? this.id,
    merchantId: merchantId ?? this.merchantId,
    branchId: branchId ?? this.branchId,
    outputProductId: outputProductId ?? this.outputProductId,
    outputProductName: outputProductName ?? this.outputProductName,
    outputUnitId: outputUnitId ?? this.outputUnitId,
    outputUnitSymbol: outputUnitSymbol ?? this.outputUnitSymbol,
    outputQuantity: outputQuantity ?? this.outputQuantity,
    version: version ?? this.version,
    name: name ?? this.name,
    expectedWasteBps: expectedWasteBps ?? this.expectedWasteBps,
    standardOverhead: standardOverhead ?? this.standardOverhead,
    isActive: isActive ?? this.isActive,
    notes: notes ?? this.notes,
    items: items ?? this.items,
    outputSellingPrice: outputSellingPrice ?? this.outputSellingPrice,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    merchantId,
    branchId,
    outputProductId,
    outputProductName,
    outputUnitId,
    outputUnitSymbol,
    outputQuantity,
    version,
    name,
    expectedWasteBps,
    standardOverhead,
    isActive,
    notes,
    items,
    outputSellingPrice,
  ];
}

class BomCostEstimate extends Equatable {
  const BomCostEstimate({
    required this.bomId,
    required this.materialsCost,
    required this.wasteCost,
    required this.overheadCost,
    required this.totalBatchCost,
    required this.unitStandardCost,
    this.outputSellingPrice,
    this.estimatedUnitMargin,
    this.estimatedMarginPercent,
  });

  final String bomId;
  final Money materialsCost;
  final Money wasteCost;
  final Money overheadCost;
  final Money totalBatchCost;
  final Money unitStandardCost;
  final Money? outputSellingPrice;
  final Money? estimatedUnitMargin;
  final double? estimatedMarginPercent;

  @override
  List<Object?> get props => [
    bomId,
    materialsCost,
    wasteCost,
    overheadCost,
    totalBatchCost,
    unitStandardCost,
    outputSellingPrice,
    estimatedUnitMargin,
    estimatedMarginPercent,
  ];
}
