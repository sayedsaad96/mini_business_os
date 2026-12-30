import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../products/domain/models/product_item_type.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/models/mrp_plan.dart';
import '../../domain/models/work_order.dart';
import '../../domain/repositories/mrp_repository.dart';
import '../../domain/services/mrp_calculator.dart';

class MrpRepositoryImpl implements MrpRepository {
  MrpRepositoryImpl(this._db, {this._authorizer});

  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;

  @override
  Future<MrpPlanSummary> calculateRequirements({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    List<MrpDemandTarget> simulatedTargets = const [],
    bool includeReorderAlerts = true,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _requireManufacturingEnabled(merchantId);

    final openOrders =
        await (_db.select(_db.productionOrders)..where(
              (o) =>
                  o.merchantId.equals(merchantId) &
                  o.branchId.equals(branchId) &
                  o.status.isIn([
                    WorkOrderStatus.draft.dbValue,
                    WorkOrderStatus.inProgress.dbValue,
                  ]),
            ))
            .get();

    final demands = await _loadOpenOrderDemands(openOrders);

    return _buildSummary(
      merchantId: merchantId,
      branchId: branchId,
      warehouseId: warehouseId,
      openWorkOrderCount: openOrders.length,
      openOrderDemands: demands,
      simulatedTargets: simulatedTargets,
      includeReorderAlerts: includeReorderAlerts,
    );
  }

  @override
  Future<MrpPlanSummary> calculateForWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _requireManufacturingEnabled(merchantId);

    final order =
        await (_db.select(_db.productionOrders)..where(
              (o) =>
                  o.id.equals(orderId) &
                  o.merchantId.equals(merchantId) &
                  o.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    if (order == null) {
      throw StateError(l10n('أمر التشغيل غير موجود', 'Work order not found'));
    }

    final isOpen =
        order.status == WorkOrderStatus.draft.dbValue ||
        order.status == WorkOrderStatus.inProgress.dbValue;
    final demands = isOpen
        ? await _loadOpenOrderDemands([order])
        : const <MrpOpenOrderDemand>[];

    String? resolvedWarehouseId;
    if (order.sourceWarehouseId != null && demands.isNotEmpty) {
      final matIds = demands.map((d) => d.materialProductId).toSet();
      final whRows =
          await (_db.select(_db.warehouseStockLevels)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.warehouseId.equals(order.sourceWarehouseId!) &
                    s.productId.isIn(matIds),
              ))
              .get();
      if (whRows.isNotEmpty) {
        resolvedWarehouseId = order.sourceWarehouseId;
      }
    }

    return _buildSummary(
      merchantId: merchantId,
      branchId: branchId,
      warehouseId: resolvedWarehouseId,
      openWorkOrderCount: isOpen ? 1 : 0,
      openOrderDemands: demands,
      simulatedTargets: const [],
      includeReorderAlerts: false,
    );
  }

  Future<List<MrpOpenOrderDemand>> _loadOpenOrderDemands(
    List<ProductionOrderEntry> orders,
  ) async {
    if (orders.isEmpty) return const [];
    final orderIds = orders.map((o) => o.id).toList();
    final orderNumberById = {for (final o in orders) o.id: o.orderNumber};
    final mats = await (_db.select(
      _db.productionOrderMaterials,
    )..where((m) => m.orderId.isIn(orderIds))).get();

    final demands = <MrpOpenOrderDemand>[];
    for (final m in mats) {
      final netIssuedRaw = m.issuedQuantityValue - m.returnedQuantityValue;
      final effectiveIssuedRaw =
          netIssuedRaw > BigInt.zero ? netIssuedRaw : BigInt.zero;
      final remainingRaw = m.plannedQuantityValue - effectiveIssuedRaw;
      if (remainingRaw <= BigInt.zero) continue;
      demands.add(
        MrpOpenOrderDemand(
          orderNumber: orderNumberById[m.orderId] ?? m.orderId,
          materialProductId: m.materialProductId,
          remainingQuantity: Quantity(
            remainingRaw.toInt(),
            scale: m.plannedQuantityScale,
          ),
        ),
      );
    }
    return demands;
  }

  Future<MrpPlanSummary> _buildSummary({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    required int openWorkOrderCount,
    required List<MrpOpenOrderDemand> openOrderDemands,
    required List<MrpDemandTarget> simulatedTargets,
    required bool includeReorderAlerts,
  }) async {
    final currency = await resolveMerchantCurrency(_db, merchantId);

    String? warehouseName;
    final warehouseStockByProduct = <String, WarehouseStockLevelEntry>{};
    if (warehouseId != null) {
      final warehouse =
          await (_db.select(_db.warehouses)..where(
                (w) =>
                    w.id.equals(warehouseId) &
                    w.merchantId.equals(merchantId) &
                    w.branchId.equals(branchId),
              ))
              .getSingleOrNull();
      if (warehouse == null) {
        throw StateError(
          l10n('المخزن المحدد غير موجود', 'Selected warehouse not found'),
        );
      }
      warehouseName = warehouse.name;
      final whStocks =
          await (_db.select(_db.warehouseStockLevels)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.warehouseId.equals(warehouseId),
              ))
              .get();
      for (final ws in whStocks) {
        warehouseStockByProduct[ws.productId] = ws;
      }
    }

    final productRows =
        await (_db.select(_db.products)..where(
              (p) =>
                  p.merchantId.equals(merchantId) &
                  p.branchId.equals(branchId) &
                  p.isActive.equals(true) &
                  p.trackStock.equals(true),
            ))
            .get();
    final unitRows = await (_db.select(
      _db.units,
    )..where((u) => u.merchantId.equals(merchantId) & u.branchId.equals(branchId))).get();
    final unitsById = {for (final u in unitRows) u.id: u};

    final stockRows =
        await (_db.select(_db.stockLevels)..where(
              (s) =>
                  s.merchantId.equals(merchantId) &
                  s.branchId.equals(branchId),
            ))
            .get();
    final stockByProduct = {for (final s in stockRows) s.productId: s};

    final lastSupplierByProduct = await _loadLastSupplierByProduct(
      merchantId: merchantId,
      branchId: branchId,
    );

    final products = <String, MrpProductSnapshot>{};
    for (final p in productRows) {
      final unit = unitsById[p.baseUnitId];
      final unitScale = unit?.scale ?? 1;
      final branchStock = stockByProduct[p.id];
      final Quantity availableStock;
      if (warehouseId != null) {
        final ws = warehouseStockByProduct[p.id];
        availableStock = ws == null
            ? Quantity.zero(scale: unitScale)
            : Quantity(
                ws.currentQuantityValue.toInt(),
                scale: ws.quantityScale,
              ).convertToScale(unitScale);
      } else {
        availableStock = branchStock == null
            ? Quantity.zero(scale: unitScale)
            : Quantity(
                branchStock.currentQuantityValue.toInt(),
                scale: branchStock.quantityScale,
              ).convertToScale(unitScale);
      }

      final unitCostMinor =
          (branchStock != null && branchStock.averageCost > 0)
          ? branchStock.averageCost
          : p.purchaseCost;
      final lastSupplier = lastSupplierByProduct[p.id];

      products[p.id] = MrpProductSnapshot(
        productId: p.id,
        productName: p.name,
        itemType: ProductItemType.fromDb(p.itemType),
        unitId: p.baseUnitId,
        unitSymbol: unit?.symbol ?? '',
        unitScale: unitScale,
        availableStock: availableStock,
        reorderLevel: p.reorderLevelValue != null
            ? Quantity(p.reorderLevelValue!.toInt(), scale: unitScale)
            : null,
        unitCost: Money(unitCostMinor, currency: currency),
        lastSupplierId: lastSupplier?.id,
        lastSupplierName: lastSupplier?.name,
      );
    }

    final bomRows =
        await (_db.select(_db.billOfMaterials)
              ..where(
                (b) =>
                    b.merchantId.equals(merchantId) &
                    b.branchId.equals(branchId) &
                    b.isActive.equals(true),
              )
              ..orderBy([(b) => OrderingTerm.desc(b.version)]))
            .get();
    final bomIds = bomRows.map((b) => b.id).toList();
    final bomItemRows = bomIds.isEmpty
        ? const <BomItemEntry>[]
        : await (_db.select(
            _db.bomItems,
          )..where((i) => i.bomId.isIn(bomIds))).get();
    final itemsByBom = <String, List<BomItem>>{};
    for (final item in bomItemRows) {
      itemsByBom
          .putIfAbsent(item.bomId, () => [])
          .add(
            BomItem(
              id: item.id,
              bomId: item.bomId,
              materialProductId: item.materialProductId,
              unitId: item.unitId,
              quantity: Quantity(
                item.quantityValue.toInt(),
                scale: item.quantityScale,
              ),
              wasteAllowanceBps: item.wasteAllowanceBps,
              notes: item.notes,
            ),
          );
    }

    final bomsById = <String, BillOfMaterial>{};
    final activeBomsByOutputProduct = <String, BillOfMaterial>{};
    for (final b in bomRows) {
      final bom = BillOfMaterial(
        id: b.id,
        merchantId: b.merchantId,
        branchId: b.branchId,
        outputProductId: b.outputProductId,
        outputUnitId: b.outputUnitId,
        outputQuantity: Quantity(
          b.outputQuantityValue.toInt(),
          scale: b.outputQuantityScale,
        ),
        version: b.version,
        name: b.name,
        expectedWasteBps: b.expectedWasteBps,
        standardOverhead: Money(b.standardOverheadMinor, currency: currency),
        isActive: b.isActive,
        notes: b.notes,
        items: itemsByBom[b.id] ?? const [],
        createdAt: b.createdAt,
        updatedAt: b.updatedAt,
      );
      bomsById[b.id] = bom;
      activeBomsByOutputProduct.putIfAbsent(b.outputProductId, () => bom);
    }

    return MrpCalculator.compute(
      merchantId: merchantId,
      branchId: branchId,
      warehouseId: warehouseId,
      warehouseName: warehouseName,
      currency: currency,
      generatedAt: DateTime.now().toUtc(),
      openWorkOrderCount: openWorkOrderCount,
      products: products,
      openOrderDemands: openOrderDemands,
      activeBomsByOutputProduct: activeBomsByOutputProduct,
      bomsById: bomsById,
      simulatedTargets: simulatedTargets,
      includeReorderAlerts: includeReorderAlerts,
    );
  }

  Future<Map<String, ({String id, String name})>> _loadLastSupplierByProduct({
    required String merchantId,
    required String branchId,
  }) async {
    final purchases =
        await (_db.select(_db.purchases)
              ..where(
                (p) =>
                    p.merchantId.equals(merchantId) &
                    p.branchId.equals(branchId) &
                    p.status.isNotValue('cancelled'),
              )
              ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
            .get();
    if (purchases.isEmpty) return const {};

    final purchaseIds = purchases.map((p) => p.id).toList();
    final supplierIds = purchases.map((p) => p.supplierId).toSet();
    final suppliers = await (_db.select(
      _db.suppliers,
    )..where((s) => s.id.isIn(supplierIds))).get();
    final supplierNameById = {for (final s in suppliers) s.id: s.name};

    final purchaseItems = await (_db.select(
      _db.purchaseItems,
    )..where((i) => i.purchaseId.isIn(purchaseIds))).get();
    final itemsByPurchase = <String, List<PurchaseItemEntry>>{};
    for (final item in purchaseItems) {
      itemsByPurchase.putIfAbsent(item.purchaseId, () => []).add(item);
    }

    final result = <String, ({String id, String name})>{};
    for (final purchase in purchases) {
      final supplierName = supplierNameById[purchase.supplierId];
      if (supplierName == null) continue;
      final items = itemsByPurchase[purchase.id];
      if (items == null) continue;
      for (final item in items) {
        result.putIfAbsent(
          item.productId,
          () => (id: purchase.supplierId, name: supplierName),
        );
      }
    }
    return result;
  }

  Future<void> _requireManufacturingEnabled(String merchantId) async {
    final merchant = await (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(merchantId))).getSingleOrNull();
    if (merchant?.businessPreset == BusinessPreset.factoryOperations.code) {
      return;
    }
    final settings = await (_db.select(
      _db.merchantSettings,
    )..where((s) => s.merchantId.equals(merchantId))).getSingleOrNull();
    if (settings?.manufacturingEnabled == true) return;
    throw StateError(
      l10n(
        'ميزة التصنيع غير مفعّلة لهذا النشاط',
        'Manufacturing is not enabled for this business',
      ),
    );
  }
}
