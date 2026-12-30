import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../products/domain/models/product_item_type.dart';
import '../models/bill_of_material.dart';
import '../models/mrp_plan.dart';

class MrpCalculator {
  const MrpCalculator._();

  static MrpPlanSummary compute({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    String? warehouseName,
    required Currency currency,
    required DateTime generatedAt,
    required int openWorkOrderCount,
    required Map<String, MrpProductSnapshot> products,
    required List<MrpOpenOrderDemand> openOrderDemands,
    required Map<String, BillOfMaterial> activeBomsByOutputProduct,
    required Map<String, BillOfMaterial> bomsById,
    List<MrpDemandTarget> simulatedTargets = const [],
    bool includeReorderAlerts = true,
  }) {
    final openByProduct = <String, BigInt>{};
    final ordersByProduct = <String, Set<String>>{};

    for (final demand in openOrderDemands) {
      if (!demand.remainingQuantity.isPositive) continue;
      final snap = products[demand.materialProductId];
      final targetScale = snap?.unitScale ?? demand.remainingQuantity.scale;
      final qtyRaw = BigInt.from(
        demand.remainingQuantity.convertToScale(targetScale).rawValue,
      );
      if (qtyRaw <= BigInt.zero) continue;
      openByProduct[demand.materialProductId] =
          (openByProduct[demand.materialProductId] ?? BigInt.zero) + qtyRaw;
      ordersByProduct
          .putIfAbsent(demand.materialProductId, () => <String>{})
          .add(demand.orderNumber);
    }

    final remainingSemiFinishedStock = <String, BigInt>{};
    for (final entry in products.entries) {
      final snap = entry.value;
      if (snap.itemType != ProductItemType.semiFinished) continue;
      final availRaw = BigInt.from(
        snap.availableStock.convertToScale(snap.unitScale).rawValue,
      );
      final openRaw = openByProduct[entry.key] ?? BigInt.zero;
      final net = availRaw - openRaw;
      remainingSemiFinishedStock[entry.key] = net > BigInt.zero ? net : BigInt.zero;
    }

    final simByProduct = <String, BigInt>{};

    void accumulateSim(String productId, Quantity qty) {
      final snap = products[productId];
      final targetScale = snap?.unitScale ?? qty.scale;
      final qtyRaw = BigInt.from(qty.convertToScale(targetScale).rawValue);
      if (qtyRaw <= BigInt.zero) return;
      simByProduct[productId] = (simByProduct[productId] ?? BigInt.zero) + qtyRaw;
    }

    void explode({
      required String productId,
      String? bomId,
      required Quantity requiredQty,
      required Set<String> visiting,
    }) {
      if (!requiredQty.isPositive) return;
      final bom =
          (bomId != null ? bomsById[bomId] : null) ??
          activeBomsByOutputProduct[productId];
      if (bom == null ||
          bom.items.isEmpty ||
          !bom.outputQuantity.isPositive ||
          visiting.contains(productId)) {
        accumulateSim(productId, requiredQty);
        return;
      }

      final nextVisiting = {...visiting, productId};
      for (final item in bom.items) {
        if (!item.quantity.isPositive) continue;
        final effectiveRaw = item.wasteAllowanceBps > 0
            ? StockValuation.roundRatio(
                BigInt.from(item.quantity.rawValue) *
                    BigInt.from(10000 + item.wasteAllowanceBps),
                BigInt.from(10000),
              )
            : BigInt.from(item.quantity.rawValue);
        var scaledRaw = StockValuation.roundRatio(
          effectiveRaw *
              BigInt.from(requiredQty.rawValue) *
              BigInt.from(bom.outputQuantity.scale),
          BigInt.from(bom.outputQuantity.rawValue) *
              BigInt.from(requiredQty.scale),
        );
        if (scaledRaw <= BigInt.zero) {
          scaledRaw = BigInt.one;
        }

        final childSnap = products[item.materialProductId];
        final childScale = childSnap?.unitScale ?? item.quantity.scale;
        final needQty = Quantity(
          scaledRaw.toInt(),
          scale: item.quantity.scale,
        ).convertToScale(childScale);
        final needRaw = BigInt.from(needQty.rawValue);
        if (needRaw <= BigInt.zero) continue;

        final canExplodeSemiFinished =
            childSnap != null &&
            childSnap.itemType == ProductItemType.semiFinished &&
            activeBomsByOutputProduct.containsKey(item.materialProductId) &&
            !nextVisiting.contains(item.materialProductId);

        if (canExplodeSemiFinished) {
          final avail =
              remainingSemiFinishedStock[item.materialProductId] ?? BigInt.zero;
          final useFromStock = needRaw <= avail ? needRaw : avail;
          remainingSemiFinishedStock[item.materialProductId] =
              avail - useFromStock;
          final netToMake = needRaw - useFromStock;
          if (netToMake > BigInt.zero) {
            explode(
              productId: item.materialProductId,
              requiredQty: Quantity(netToMake.toInt(), scale: childScale),
              visiting: nextVisiting,
            );
          }
        } else {
          accumulateSim(item.materialProductId, needQty);
        }
      }
    }

    for (final target in simulatedTargets) {
      if (!target.targetQuantity.isPositive) continue;
      explode(
        productId: target.productId,
        bomId: target.bomId,
        requiredQty: target.targetQuantity,
        visiting: const <String>{},
      );
    }

    final candidateIds = <String>{
      ...openByProduct.keys,
      ...simByProduct.keys,
      if (includeReorderAlerts)
        for (final snap in products.values)
          if (snap.reorderLevel != null &&
              snap.reorderLevel!.isPositive &&
              snap.availableStock < snap.reorderLevel!)
            snap.productId,
    };

    final items = <MrpMaterialRequirement>[];
    for (final productId in candidateIds) {
      final snap = products[productId];
      if (snap == null) continue;

      final scale = snap.unitScale;
      final availRaw = BigInt.from(
        snap.availableStock.convertToScale(scale).rawValue,
      );
      final openRaw = openByProduct[productId] ?? BigInt.zero;
      final simRaw = simByProduct[productId] ?? BigInt.zero;
      final totalReqRaw = openRaw + simRaw;
      final shortageRaw =
          totalReqRaw > availRaw ? totalReqRaw - availRaw : BigInt.zero;
      final projectedAfterDemand =
          availRaw > totalReqRaw ? availRaw - totalReqRaw : BigInt.zero;
      final reorderRaw = snap.reorderLevel != null
          ? BigInt.from(snap.reorderLevel!.convertToScale(scale).rawValue)
          : BigInt.zero;
      final reorderGapRaw =
          (snap.reorderLevel != null && reorderRaw > projectedAfterDemand)
          ? reorderRaw - projectedAfterDemand
          : BigInt.zero;
      final recommendedRaw = shortageRaw + reorderGapRaw;

      final recommendedQty = Quantity(recommendedRaw.toInt(), scale: scale);
      final unitCost = Money(snap.unitCost.minorUnits, currency: currency);
      final estCostMinor =
          recommendedQty.isPositive && unitCost.minorUnits > 0
          ? StockValuation.toMinorUnits(
              StockValuation.valueAtUnitCost(
                recommendedQty,
                unitCost.minorUnits,
              ),
            )
          : 0;

      final drivingOrders = (ordersByProduct[productId]?.toList() ?? <String>[])
        ..sort();

      items.add(
        MrpMaterialRequirement(
          materialProductId: snap.productId,
          materialProductName: snap.productName,
          itemType: snap.itemType,
          unitId: snap.unitId,
          unitSymbol: snap.unitSymbol,
          unitScale: scale,
          availableStock: Quantity(availRaw.toInt(), scale: scale),
          openOrdersRequirement: Quantity(openRaw.toInt(), scale: scale),
          simulatedDemandRequirement: Quantity(simRaw.toInt(), scale: scale),
          reorderLevel: snap.reorderLevel?.convertToScale(scale),
          totalRequired: Quantity(totalReqRaw.toInt(), scale: scale),
          netShortage: Quantity(shortageRaw.toInt(), scale: scale),
          reorderGap: Quantity(reorderGapRaw.toInt(), scale: scale),
          recommendedPurchaseQuantity: recommendedQty,
          estimatedUnitCost: unitCost,
          estimatedPurchaseCost: Money(estCostMinor, currency: currency),
          lastSupplierId: snap.lastSupplierId,
          lastSupplierName: snap.lastSupplierName,
          drivingOrderNumbers: drivingOrders,
        ),
      );
    }

    items.sort((a, b) {
      if (a.hasShortage != b.hasShortage) return a.hasShortage ? -1 : 1;
      if (a.isBelowReorder != b.isBelowReorder) {
        return a.isBelowReorder ? -1 : 1;
      }
      final costCmp = b.estimatedPurchaseCost.minorUnits.compareTo(
        a.estimatedPurchaseCost.minorUnits,
      );
      if (costCmp != 0) return costCmp;
      return a.materialProductName.compareTo(b.materialProductName);
    });

    return MrpPlanSummary(
      merchantId: merchantId,
      branchId: branchId,
      warehouseId: warehouseId,
      warehouseName: warehouseName,
      currency: currency,
      generatedAt: generatedAt,
      openWorkOrderCount: openWorkOrderCount,
      simulatedTargetCount: simulatedTargets
          .where((t) => t.targetQuantity.isPositive)
          .length,
      items: items,
    );
  }
}
