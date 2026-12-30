import 'package:equatable/equatable.dart';

import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../products/domain/models/product_item_type.dart';
import '../../../purchases/domain/models/purchase_prefill.dart';

class MrpDemandTarget extends Equatable {
  const MrpDemandTarget({
    required this.productId,
    this.bomId,
    required this.targetQuantity,
    this.productName,
    this.unitSymbol,
  });

  final String productId;
  final String? bomId;
  final Quantity targetQuantity;
  final String? productName;
  final String? unitSymbol;

  @override
  List<Object?> get props => [
    productId,
    bomId,
    targetQuantity,
    productName,
    unitSymbol,
  ];
}

class MrpProductSnapshot {
  const MrpProductSnapshot({
    required this.productId,
    required this.productName,
    required this.itemType,
    required this.unitId,
    required this.unitSymbol,
    required this.unitScale,
    required this.availableStock,
    this.reorderLevel,
    required this.unitCost,
    this.lastSupplierId,
    this.lastSupplierName,
  });

  final String productId;
  final String productName;
  final ProductItemType itemType;
  final String unitId;
  final String unitSymbol;
  final int unitScale;
  final Quantity availableStock;
  final Quantity? reorderLevel;
  final Money unitCost;
  final String? lastSupplierId;
  final String? lastSupplierName;
}

class MrpOpenOrderDemand {
  const MrpOpenOrderDemand({
    required this.orderNumber,
    required this.materialProductId,
    required this.remainingQuantity,
  });

  final String orderNumber;
  final String materialProductId;
  final Quantity remainingQuantity;
}

class MrpMaterialRequirement extends Equatable {
  const MrpMaterialRequirement({
    required this.materialProductId,
    required this.materialProductName,
    required this.itemType,
    required this.unitId,
    required this.unitSymbol,
    required this.unitScale,
    required this.availableStock,
    required this.openOrdersRequirement,
    required this.simulatedDemandRequirement,
    this.reorderLevel,
    required this.totalRequired,
    required this.netShortage,
    required this.reorderGap,
    required this.recommendedPurchaseQuantity,
    required this.estimatedUnitCost,
    required this.estimatedPurchaseCost,
    this.lastSupplierId,
    this.lastSupplierName,
    this.drivingOrderNumbers = const [],
  });

  final String materialProductId;
  final String materialProductName;
  final ProductItemType itemType;
  final String unitId;
  final String unitSymbol;
  final int unitScale;
  final Quantity availableStock;
  final Quantity openOrdersRequirement;
  final Quantity simulatedDemandRequirement;
  final Quantity? reorderLevel;
  final Quantity totalRequired;
  final Quantity netShortage;
  final Quantity reorderGap;
  final Quantity recommendedPurchaseQuantity;
  final Money estimatedUnitCost;
  final Money estimatedPurchaseCost;
  final String? lastSupplierId;
  final String? lastSupplierName;
  final List<String> drivingOrderNumbers;

  bool get hasShortage => netShortage.isPositive;
  bool get isBelowReorder => reorderGap.isPositive;
  bool get needsPurchase => recommendedPurchaseQuantity.isPositive;

  @override
  List<Object?> get props => [
    materialProductId,
    materialProductName,
    itemType,
    unitId,
    unitSymbol,
    unitScale,
    availableStock,
    openOrdersRequirement,
    simulatedDemandRequirement,
    reorderLevel,
    totalRequired,
    netShortage,
    reorderGap,
    recommendedPurchaseQuantity,
    estimatedUnitCost,
    estimatedPurchaseCost,
    lastSupplierId,
    lastSupplierName,
    drivingOrderNumbers,
  ];
}

class MrpPlanSummary extends Equatable {
  const MrpPlanSummary({
    required this.merchantId,
    required this.branchId,
    this.warehouseId,
    this.warehouseName,
    required this.currency,
    required this.generatedAt,
    required this.openWorkOrderCount,
    required this.simulatedTargetCount,
    required this.items,
  });

  final String merchantId;
  final String branchId;
  final String? warehouseId;
  final String? warehouseName;
  final Currency currency;
  final DateTime generatedAt;
  final int openWorkOrderCount;
  final int simulatedTargetCount;
  final List<MrpMaterialRequirement> items;

  List<MrpMaterialRequirement> get shortageItems =>
      items.where((i) => i.hasShortage).toList();

  List<MrpMaterialRequirement> get reorderAlertItems =>
      items.where((i) => !i.hasShortage && i.isBelowReorder).toList();

  List<MrpMaterialRequirement> get actionableItems =>
      items.where((i) => i.needsPurchase).toList();

  Money get totalEstimatedPurchaseCost => items.fold(
    Money.zero(currency: currency),
    (sum, item) => sum + item.estimatedPurchaseCost,
  );

  PurchasePrefillRequest toPurchasePrefill({
    Iterable<String>? materialProductIds,
    String? notes,
  }) {
    final filter = materialProductIds?.toSet();
    final selected = actionableItems
        .where((item) => filter == null || filter.contains(item.materialProductId))
        .toList();

    final lines = selected
        .map(
          (item) => PurchasePrefillLine(
            productId: item.materialProductId,
            quantity: item.recommendedPurchaseQuantity,
            unitCost: item.estimatedUnitCost,
          ),
        )
        .toList();

    String? commonSupplierId;
    if (selected.isNotEmpty &&
        selected.every((item) => item.lastSupplierId != null && item.lastSupplierId!.isNotEmpty)) {
      final distinctSuppliers = selected.map((item) => item.lastSupplierId!).toSet();
      if (distinctSuppliers.length == 1) {
        commonSupplierId = distinctSuppliers.first;
      }
    }

    return PurchasePrefillRequest(
      supplierId: commonSupplierId,
      notes: notes,
      lines: lines,
    );
  }

  @override
  List<Object?> get props => [
    merchantId,
    branchId,
    warehouseId,
    warehouseName,
    currency,
    generatedAt,
    openWorkOrderCount,
    simulatedTargetCount,
    items,
  ];
}
