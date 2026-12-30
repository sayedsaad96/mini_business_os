import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/database/warehouse_issue.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/canonical_json.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../inventory/domain/models/stock_movement.dart';
import '../../domain/models/work_order.dart';
import '../../domain/repositories/work_order_repository.dart';

class WorkOrderRepositoryImpl implements WorkOrderRepository {
  WorkOrderRepositoryImpl(
    this._db,
    this._gateway, {
    this._authorizer,
  });

  final AppDatabase _db;
  final PostingGateway _gateway;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  @override
  Future<List<WorkOrder>> getWorkOrders({
    required String merchantId,
    required String branchId,
    WorkOrderStatus? status,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.productionOrders)
      ..where(
        (o) => o.merchantId.equals(merchantId) & o.branchId.equals(branchId),
      );
    if (status != null) {
      query.where((o) => o.status.equals(status.dbValue));
    }
    query.orderBy([
      (o) => OrderingTerm.desc(o.createdAt),
      (o) => OrderingTerm.desc(o.orderNumber),
    ]);
    final rows = await query.get();
    return _hydrateOrders(merchantId, branchId, rows);
  }

  @override
  Future<WorkOrder?> getWorkOrderById(
    String id, {
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final row =
        await (_db.select(_db.productionOrders)..where(
              (o) =>
                  o.id.equals(id) &
                  o.merchantId.equals(merchantId) &
                  o.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return (await _hydrateOrders(merchantId, branchId, [row])).single;
  }

  @override
  Future<WorkOrder> createWorkOrder({
    required String merchantId,
    required String branchId,
    String? bomId,
    required String outputProductId,
    required String outputUnitId,
    required Quantity plannedQuantity,
    String? sourceWarehouseId,
    String? targetWarehouseId,
    String? batchCode,
    DateTime? expiryDate,
    String? notes,
    String? createdByUserId,
    List<WorkOrderMaterialDraft>? customMaterials,
  }) async {
    final session = await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (!plannedQuantity.isPositive) {
      throw ArgumentError(
        l10n(
          'الكمية المخططة للإنتاج يجب أن تكون أكبر من صفر',
          'Planned production quantity must be greater than zero',
        ),
      );
    }

    final orderId = _uuid.v4();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      await _requireManufacturingEnabled(merchantId);
      final outputProduct = await StockQuantity.requireProduct(
        _db,
        merchantId: merchantId,
        branchId: branchId,
        productId: outputProductId,
      );
      final outputUnit = await StockQuantity.requireUnit(
        _db,
        merchantId: merchantId,
        branchId: branchId,
        unitId: outputUnitId,
      );
      if (!outputProduct.isActive ||
          !outputProduct.trackStock ||
          outputProduct.baseUnitId != outputUnit.id ||
          outputUnit.scale != plannedQuantity.scale) {
        throw ArgumentError(
          l10n(
            'وحدة المنتج التام أو مقياسها لا يطابق التعريف الأساسي للصنف',
            'Output unit or scale does not match the product base unit',
          ),
        );
      }

      final selectedBom = _cleanOptional(bomId);
      BomEntry? bom;
      if (selectedBom != null) {
        bom =
            await (_db.select(_db.billOfMaterials)..where(
                  (b) =>
                      b.id.equals(selectedBom) &
                      b.merchantId.equals(merchantId) &
                      b.branchId.equals(branchId) &
                      b.outputProductId.equals(outputProductId) &
                      b.outputUnitId.equals(outputUnitId) &
                      b.isActive.equals(true),
                ))
                .getSingleOrNull();
        if (bom == null) {
          throw StateError(
            l10n(
              'اختَر وصفة نشطة للمنتج ووحدته في هذا الفرع',
              'Select an active recipe for this product and unit in this branch',
            ),
          );
        }
      }
      final drafts = <WorkOrderMaterialDraft>[];
      if (customMaterials != null && customMaterials.isNotEmpty) {
        final seen = <String>{};
        for (final mat in customMaterials) {
          if (mat.materialProductId == outputProductId) {
            throw StateError(
              l10n(
                'لا يمكن استخدام المنتج التام كمكوّن لنفسه',
                'Output product cannot be used as its own material',
              ),
            );
          }
          if (!seen.add(mat.materialProductId)) {
            throw ArgumentError(
              l10n(
                'لا يمكن تكرار نفس الخامة في أمر التشغيل',
                'Duplicate material in work order',
              ),
            );
          }
          if (!mat.plannedQuantity.isPositive) {
            throw ArgumentError(
              l10n(
                'كمية كل خامة يجب أن تكون أكبر من صفر',
                'Each material quantity must be greater than zero',
              ),
            );
          }
          drafts.add(mat);
        }
      } else if (bom != null) {
        final bomItems = await (_db.select(
          _db.bomItems,
        )..where((i) => i.bomId.equals(selectedBom!))).get();
        if (bomItems.isEmpty) {
          throw StateError(
            l10n('الوصفة لا تحتوي على مكونات', 'Selected BOM has no materials'),
          );
        }
        for (final item in bomItems) {
          final effectiveRaw = item.wasteAllowanceBps > 0
              ? StockValuation.roundRatio(
                  item.quantityValue *
                      BigInt.from(10000 + item.wasteAllowanceBps),
                  BigInt.from(10000),
                )
              : item.quantityValue;
          var scaledRaw = StockValuation.roundRatio(
            effectiveRaw *
                BigInt.from(plannedQuantity.rawValue) *
                BigInt.from(bom.outputQuantityScale),
            bom.outputQuantityValue * BigInt.from(plannedQuantity.scale),
          );
          if (scaledRaw <= BigInt.zero) scaledRaw = BigInt.one;
          drafts.add(
            WorkOrderMaterialDraft(
              materialProductId: item.materialProductId,
              unitId: item.unitId,
              plannedQuantity: Quantity(
                scaledRaw.toInt(),
                scale: item.quantityScale,
              ),
              warehouseId: sourceWarehouseId,
            ),
          );
        }
      } else {
        throw ArgumentError(
          l10n(
            'اختر وصفة (BOM) أو أضف الخامات المطلوبة يدوياً',
            'Select a BOM or add required materials manually',
          ),
        );
      }

      for (final mat in drafts) {
        final product = await StockQuantity.requireProduct(
          _db,
          merchantId: merchantId,
          branchId: branchId,
          productId: mat.materialProductId,
        );
        final unit = await StockQuantity.requireUnit(
          _db,
          merchantId: merchantId,
          branchId: branchId,
          unitId: mat.unitId,
        );
        if (!product.isActive ||
            !product.trackStock ||
            product.baseUnitId != unit.id ||
            unit.scale != mat.plannedQuantity.scale) {
          throw ArgumentError(
            l10n(
              'راجع الخامة ووحدة القياس الأساسية للصنف',
              'Check the material and its base unit',
            ),
          );
        }
        if (mat.warehouseId != null && mat.warehouseId != sourceWarehouseId) {
          await _requireWarehouse(mat.warehouseId!, merchantId, branchId);
        }
      }
      if (sourceWarehouseId != null) {
        await _requireWarehouse(sourceWarehouseId, merchantId, branchId);
      }
      if (targetWarehouseId != null) {
        await _requireWarehouse(targetWarehouseId, merchantId, branchId);
      }

      final orderNumber = await _nextOrderNumber(merchantId, branchId);
      final cleanBatch = _cleanOptional(batchCode);
      final cleanNotes = _cleanOptional(notes);

      await _db
          .into(_db.productionOrders)
          .insert(
            ProductionOrdersCompanion.insert(
              id: orderId,
              merchantId: merchantId,
              branchId: branchId,
              orderNumber: orderNumber,
              bomId: Value(selectedBom),
              outputProductId: outputProductId,
              outputUnitId: outputUnitId,
              sourceWarehouseId: Value(sourceWarehouseId),
              targetWarehouseId: Value(targetWarehouseId),
              plannedQuantityValue: BigInt.from(plannedQuantity.rawValue),
              plannedQuantityScale: Value(plannedQuantity.scale),
              status: Value(WorkOrderStatus.draft.dbValue),
              batchCode: Value(cleanBatch),
              expiryDate: Value(expiryDate),
              notes: Value(cleanNotes),
              createdByUserId: Value(session?.userId ?? createdByUserId),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      for (final draft in drafts) {
        await _db
            .into(_db.productionOrderMaterials)
            .insert(
              ProductionOrderMaterialsCompanion.insert(
                id: _uuid.v4(),
                orderId: orderId,
                materialProductId: draft.materialProductId,
                unitId: draft.unitId,
                warehouseId: Value(draft.warehouseId ?? sourceWarehouseId),
                plannedQuantityValue: BigInt.from(
                  draft.plannedQuantity.rawValue,
                ),
                plannedQuantityScale: Value(draft.plannedQuantity.scale),
                issuedQuantityScale: Value(draft.plannedQuantity.scale),
                returnedQuantityScale: Value(draft.plannedQuantity.scale),
                createdAt: Value(now),
              ),
            );
      }
    });

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> startAndIssueMaterials({
    required String orderId,
    required String merchantId,
    required String branchId,
    Map<String, Quantity>? customIssueQuantities,
    String? warehouseId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _gateway.post(
      PostingRequest(
        transactionId: 'wo:$orderId:start',
        merchantId: merchantId,
        branchId: branchId,
        action: stockMovementAction,
        payloadHash: contentHash({
          'op': 'wo_start',
          'order_id': orderId,
          'warehouse_id': warehouseId,
          if (customIssueQuantities != null)
            'custom': {
              for (final e in customIssueQuantities.entries)
                e.key: [e.value.rawValue.toString(), e.value.scale],
            },
        }),
      ),
      (context) async {
        await _requireManufacturingEnabled(merchantId);
        final order = await _requireOrder(orderId, merchantId, branchId);
        if (order.status != WorkOrderStatus.draft.dbValue) {
          throw StateError(
            l10n(
              'لا يمكن بدء إلا أمر تشغيل في حالة مسودة',
              'Only draft work orders can be started',
            ),
          );
        }
        final materials = await (_db.select(
          _db.productionOrderMaterials,
        )..where((m) => m.orderId.equals(order.id))).get();
        if (materials.isEmpty) {
          throw StateError(
            l10n(
              'أمر التشغيل لا يحتوي على خامات لصرفها',
              'Work order has no materials to issue',
            ),
          );
        }

        final now = DateTime.now().toUtc();
        final movements = <StockMovementEntry>[];
        final updatedLevels = <StockLevelEntry>[];
        var materialValue = BigInt.zero;

        for (final mat in materials) {
          final plannedQty = Quantity(
            mat.plannedQuantityValue.toInt(),
            scale: mat.plannedQuantityScale,
          );
          final issueQty =
              customIssueQuantities?[mat.materialProductId] ?? plannedQty;
          if (issueQty.isNegative) {
            throw ArgumentError(
              l10n(
                'كمية الصرف لا يمكن أن تكون سالبة',
                'Issue quantity cannot be negative',
              ),
            );
          }
          if (issueQty.isZero) continue;

          final stock = await StockQuantity.load(
            _db,
            merchantId: merchantId,
            branchId: branchId,
            productId: mat.materialProductId,
          );
          if (stock.unit.id != mat.unitId ||
              !stock.product.isActive ||
              !stock.product.trackStock ||
              mat.materialProductId == order.outputProductId) {
            throw StateError(
              l10n(
                'راجع خامات أمر التشغيل ووحداتها',
                'Review the work order materials and units',
              ),
            );
          }
          final change = stock.issue(issueQty);
          final resolvedWh = await issueWarehouseStock(
            _db,
            stock,
            change.quantityRaw,
            warehouseId:
                warehouseId ?? mat.warehouseId ?? order.sourceWarehouseId,
          );
          final issueValue = change.valueDelta != null
              ? change.valueDelta!.abs()
              : StockValuation.valueAtUnitCost(
                  issueQty,
                  stock.level?.averageCost ?? stock.product.purchaseCost,
                );
          final unitCostMinor = StockValuation.unitCostMinor(
            issueValue,
            BigInt.from(issueQty.rawValue),
            issueQty.scale,
          );
          final lineCostMinor = StockValuation.toMinorUnits(issueValue);
          materialValue += issueValue;

          final level = StockLevelEntry(
            id: stock.level?.id ?? _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            productId: stock.product.id,
            currentQuantityValue: change.quantityRaw,
            quantityScale: issueQty.scale,
            inventoryValue: change.inventoryValue,
            needsValuationReview: change.needsReview,
            averageCost: change.averageCost(issueQty.scale) ?? unitCostMinor,
            lastCost: stock.level?.lastCost ?? unitCostMinor,
            updatedAt: now,
          );
          final movement = StockMovementEntry(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            productId: stock.product.id,
            movementType: StockMovementType.productionIssue.toDbString(),
            quantityValue: -BigInt.from(issueQty.rawValue),
            quantityScale: issueQty.scale,
            inventoryValueDelta: change.valueDelta,
            costPrice: unitCostMinor,
            referenceType: 'work_order',
            referenceId: order.id,
            warehouseId: resolvedWh,
            notes: order.orderNumber,
            createdAt: now,
            createdByUserId: context.actorId,
          );
          await _db.into(_db.stockLevels).insertOnConflictUpdate(level);
          await _db.into(_db.stockMovements).insert(movement);
          updatedLevels.add(level);
          movements.add(movement);

          await (_db.update(_db.productionOrderMaterials)
                ..where((m) => m.id.equals(mat.id)))
              .write(
                ProductionOrderMaterialsCompanion(
                  warehouseId: Value(resolvedWh),
                  issuedQuantityValue: Value(BigInt.from(issueQty.rawValue)),
                  issuedQuantityScale: Value(issueQty.scale),
                  unitCostSnapshot: Value(unitCostMinor),
                  totalCostMinor: Value(lineCostMinor),
                ),
              );
        }

        final totalMaterialCostMinor = StockValuation.toMinorUnits(
          materialValue,
        );
        final totalCost = totalMaterialCostMinor + order.overheadCostMinor;
        await (_db.update(
          _db.productionOrders,
        )..where((o) => o.id.equals(order.id))).write(
          ProductionOrdersCompanion(
            status: Value(WorkOrderStatus.inProgress.dbValue),
            sourceWarehouseId: Value(warehouseId ?? order.sourceWarehouseId),
            materialCostMinor: Value(totalMaterialCostMinor),
            totalCostMinor: Value(totalCost),
            startedAt: Value(now),
            updatedAt: Value(now),
          ),
        );

        return PostingCommit(
          effectiveAt: now,
          effects: {
            'work_order_start': {
              'order_id': order.id,
              'order_number': order.orderNumber,
              'material_cost_minor': totalMaterialCostMinor,
            },
            'stock_movements': [for (final m in movements) m.toJson()],
            'stock_levels': [for (final l in updatedLevels) l.toJson()],
          },
        );
      },
    );

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> issueAdditionalMaterial({
    required String orderId,
    required String merchantId,
    required String branchId,
    required String materialProductId,
    required Quantity quantity,
    String? warehouseId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (!quantity.isPositive) {
      throw ArgumentError(
        l10n(
          'الكمية الإضافية يجب أن تكون أكبر من صفر',
          'Additional issue quantity must be greater than zero',
        ),
      );
    }

    final opId = _uuid.v4();
    await _gateway.post(
      PostingRequest(
        transactionId: 'wo:$orderId:issue:$opId',
        merchantId: merchantId,
        branchId: branchId,
        action: stockMovementAction,
        payloadHash: contentHash({
          'op': 'wo_issue_more',
          'order_id': orderId,
          'material_id': materialProductId,
          'qty': [quantity.rawValue.toString(), quantity.scale],
          'warehouse_id': warehouseId,
        }),
      ),
      (context) async {
        final order = await _requireOrder(orderId, merchantId, branchId);
        if (order.status != WorkOrderStatus.inProgress.dbValue) {
          throw StateError(
            l10n(
              'لا يمكن صرف خامات إضافية إلا لأمر قيد التشغيل',
              'Additional materials can only be issued to an in-progress order',
            ),
          );
        }
        final stock = await StockQuantity.load(
          _db,
          merchantId: merchantId,
          branchId: branchId,
          productId: materialProductId,
        );
        if (materialProductId == order.outputProductId ||
            !stock.product.trackStock ||
            !stock.product.isActive) {
          throw StateError(
            l10n(
              'الخامة غير صالحة لهذا الأمر',
              'Invalid material for this order',
            ),
          );
        }
        final change = stock.issue(quantity);
        final issueValue = change.valueDelta != null
            ? change.valueDelta!.abs()
            : StockValuation.valueAtUnitCost(
                quantity,
                stock.level?.averageCost ?? stock.product.purchaseCost,
              );
        final unitCostMinor = StockValuation.unitCostMinor(
          issueValue,
          BigInt.from(quantity.rawValue),
          quantity.scale,
        );
        final addCostMinor = StockValuation.toMinorUnits(issueValue);
        final existingMat =
            await (_db.select(_db.productionOrderMaterials)..where(
                  (m) =>
                      m.orderId.equals(order.id) &
                      m.materialProductId.equals(materialProductId),
                ))
                .getSingleOrNull();
        if (existingMat != null && existingMat.unitId != stock.unit.id) {
          throw StateError(
            l10n('تغيّرت وحدة الخامة', 'Material unit has changed'),
          );
        }
        // Each material line records one source for later cancellation.
        if (existingMat != null &&
            existingMat.issuedQuantityValue >
                existingMat.returnedQuantityValue &&
            warehouseId != null &&
            warehouseId != existingMat.warehouseId) {
          throw StateError(
            l10n(
              'حوّل الكمية إلى مخزن الصرف الأصلي أولًا',
              'Transfer stock to the original issue warehouse first',
            ),
          );
        }
        final resolvedWh = await issueWarehouseStock(
          _db,
          stock,
          change.quantityRaw,
          warehouseId:
              warehouseId ??
              existingMat?.warehouseId ??
              order.sourceWarehouseId,
        );
        final now = DateTime.now().toUtc();

        final level = StockLevelEntry(
          id: stock.level?.id ?? _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: stock.product.id,
          currentQuantityValue: change.quantityRaw,
          quantityScale: quantity.scale,
          inventoryValue: change.inventoryValue,
          needsValuationReview: change.needsReview,
          averageCost: change.averageCost(quantity.scale) ?? unitCostMinor,
          lastCost: stock.level?.lastCost ?? unitCostMinor,
          updatedAt: now,
        );
        final movement = StockMovementEntry(
          id: _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: stock.product.id,
          movementType: StockMovementType.productionIssue.toDbString(),
          quantityValue: -BigInt.from(quantity.rawValue),
          quantityScale: quantity.scale,
          inventoryValueDelta: change.valueDelta,
          costPrice: unitCostMinor,
          referenceType: 'work_order',
          referenceId: order.id,
          warehouseId: resolvedWh,
          notes: '${order.orderNumber} (+)',
          createdAt: now,
          createdByUserId: context.actorId,
        );
        await _db.into(_db.stockLevels).insertOnConflictUpdate(level);
        await _db.into(_db.stockMovements).insert(movement);

        if (existingMat != null) {
          final newIssued =
              existingMat.issuedQuantityValue + BigInt.from(quantity.rawValue);
          final netRaw = newIssued - existingMat.returnedQuantityValue;
          final netValue =
              (await _materialValues(order))[materialProductId] ??
              StockValuation.fromMinorUnits(
                existingMat.totalCostMinor + addCostMinor,
              );
          final newTotalCost = StockValuation.toMinorUnits(netValue);
          final newUnitCost = netRaw > BigInt.zero
              ? StockValuation.unitCostMinor(netValue, netRaw, quantity.scale)
              : unitCostMinor;
          await (_db.update(
            _db.productionOrderMaterials,
          )..where((m) => m.id.equals(existingMat.id))).write(
            ProductionOrderMaterialsCompanion(
              issuedQuantityValue: Value(newIssued),
              issuedQuantityScale: Value(quantity.scale),
              returnedQuantityScale: Value(quantity.scale),
              unitCostSnapshot: Value(newUnitCost),
              totalCostMinor: Value(newTotalCost),
              warehouseId: Value(resolvedWh ?? existingMat.warehouseId),
            ),
          );
        } else {
          await _db
              .into(_db.productionOrderMaterials)
              .insert(
                ProductionOrderMaterialsCompanion.insert(
                  id: _uuid.v4(),
                  orderId: order.id,
                  materialProductId: materialProductId,
                  unitId: stock.unit.id,
                  warehouseId: Value(resolvedWh),
                  plannedQuantityValue: BigInt.zero,
                  plannedQuantityScale: Value(quantity.scale),
                  issuedQuantityValue: Value(BigInt.from(quantity.rawValue)),
                  issuedQuantityScale: Value(quantity.scale),
                  returnedQuantityScale: Value(quantity.scale),
                  unitCostSnapshot: Value(unitCostMinor),
                  totalCostMinor: Value(addCostMinor),
                  createdAt: Value(now),
                ),
              );
        }

        await _recalculateOrderTotals(order, now);
        return PostingCommit(
          effectiveAt: now,
          effects: {
            'work_order_issue_more': {
              'order_id': order.id,
              'material_id': materialProductId,
              'cost_minor': addCostMinor,
            },
            'stock_movements': [movement.toJson()],
            'stock_levels': [level.toJson()],
          },
        );
      },
    );

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> returnMaterial({
    required String orderId,
    required String merchantId,
    required String branchId,
    required String materialProductId,
    required Quantity quantity,
    String? warehouseId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (!quantity.isPositive) {
      throw ArgumentError(
        l10n(
          'كمية الإرجاع يجب أن تكون أكبر من صفر',
          'Return quantity must be greater than zero',
        ),
      );
    }

    final opId = _uuid.v4();
    await _gateway.post(
      PostingRequest(
        transactionId: 'wo:$orderId:return:$opId',
        merchantId: merchantId,
        branchId: branchId,
        action: stockMovementAction,
        payloadHash: contentHash({
          'op': 'wo_return',
          'order_id': orderId,
          'material_id': materialProductId,
          'qty': [quantity.rawValue.toString(), quantity.scale],
          'warehouse_id': warehouseId,
        }),
      ),
      (context) async {
        final order = await _requireOrder(orderId, merchantId, branchId);
        if (order.status != WorkOrderStatus.inProgress.dbValue) {
          throw StateError(
            l10n(
              'لا يمكن رد خامات إلا لأمر قيد التشغيل',
              'Materials can only be returned from an in-progress order',
            ),
          );
        }
        final mat = await (_db.select(_db.productionOrderMaterials)
              ..where(
                (m) =>
                    m.orderId.equals(order.id) &
                    m.materialProductId.equals(materialProductId),
              ))
            .getSingleOrNull();
        if (mat == null) {
          throw StateError(
            l10n(
              'هذه الخامة غير مسجلة ضمن أمر التشغيل',
              'Material not found on this work order',
            ),
          );
        }
        final netIssued = mat.issuedQuantityValue - mat.returnedQuantityValue;
        final returnRaw = BigInt.from(quantity.rawValue);
        if (returnRaw > netIssued) {
          throw StateError(
            l10n(
              'كمية الإرجاع تتجاوز صافي الخامات المصروفة',
              'Return quantity exceeds net issued quantity',
            ),
          );
        }

        final stock = await StockQuantity.load(
          _db,
          merchantId: merchantId,
          branchId: branchId,
          productId: materialProductId,
        );
        final value =
            (await _materialValues(order))[materialProductId] ??
            StockValuation.fromMinorUnits(mat.totalCostMinor);
        final allocation = StockValuation.applyIssue(
          onHandRaw: netIssued,
          carryingValue: value,
          issuedRaw: returnRaw,
        );
        final returnValue = allocation.issueCost;
        final returnCostMinor = StockValuation.toMinorUnits(returnValue);
        final change = stock.valueChange(quantity, valueDelta: returnValue);
        final resolvedWh =
            warehouseId ?? mat.warehouseId ?? order.sourceWarehouseId;
        final now = DateTime.now().toUtc();

        final level = StockLevelEntry(
          id: stock.level?.id ?? _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: stock.product.id,
          currentQuantityValue: change.quantityRaw,
          quantityScale: quantity.scale,
          inventoryValue: change.inventoryValue,
          needsValuationReview: change.needsReview,
          averageCost:
              change.averageCost(quantity.scale) ?? mat.unitCostSnapshot,
          lastCost: stock.level?.lastCost ?? mat.unitCostSnapshot,
          updatedAt: now,
        );
        final movement = StockMovementEntry(
          id: _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: stock.product.id,
          movementType: StockMovementType.productionReturn.toDbString(),
          quantityValue: returnRaw,
          quantityScale: quantity.scale,
          inventoryValueDelta: returnValue,
          costPrice: mat.unitCostSnapshot,
          referenceType: 'work_order',
          referenceId: order.id,
          warehouseId: resolvedWh,
          notes: '${order.orderNumber} (return)',
          createdAt: now,
          createdByUserId: context.actorId,
        );
        await _db.into(_db.stockLevels).insertOnConflictUpdate(level);
        await _db.into(_db.stockMovements).insert(movement);

        if (resolvedWh != null) {
          await _creditWarehouse(
            merchantId: merchantId,
            branchId: branchId,
            warehouseId: resolvedWh,
            productId: stock.product.id,
            deltaRaw: returnRaw,
            scale: quantity.scale,
          );
        }

        final newReturned = mat.returnedQuantityValue + returnRaw;
        final newTotalCost = StockValuation.toMinorUnits(
          allocation.remainingValue,
        );
        await (_db.update(
          _db.productionOrderMaterials,
        )..where((m) => m.id.equals(mat.id))).write(
          ProductionOrderMaterialsCompanion(
            returnedQuantityValue: Value(newReturned),
            totalCostMinor: Value(newTotalCost),
          ),
        );

        await _recalculateOrderTotals(order, now);
        return PostingCommit(
          effectiveAt: now,
          effects: {
            'work_order_return': {
              'order_id': order.id,
              'material_id': materialProductId,
              'return_cost_minor': returnCostMinor,
            },
            'stock_movements': [movement.toJson()],
            'stock_levels': [level.toJson()],
          },
        );
      },
    );

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> addCost({
    required String orderId,
    required String merchantId,
    required String branchId,
    required WorkOrderCostType costType,
    required String description,
    required Money amount,
    String? moneyAccountId,
    String? expenseId,
    String? createdByUserId,
  }) async {
    final session = await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final desc = description.trim();
    if (desc.isEmpty) {
      throw ArgumentError(
        l10n('وصف التكلفة الصناعية مطلوب', 'Cost description is required'),
      );
    }
    if (amount.currency != await resolveMerchantCurrency(_db, merchantId)) {
      throw ArgumentError(
        l10n(
          'أدخل التكلفة بعملة المنشأة',
          'Use the business currency for this cost',
        ),
      );
    }
    if (!amount.isPositive) {
      throw ArgumentError(
        l10n(
          'قيمة التكلفة يجب أن تكون أكبر من صفر',
          'Cost amount must be greater than zero',
        ),
      );
    }
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      final order = await _requireOrder(orderId, merchantId, branchId);
      if (order.status != WorkOrderStatus.draft.dbValue &&
          order.status != WorkOrderStatus.inProgress.dbValue) {
        throw StateError(
          l10n(
            'لا يمكن إضافة تكاليف لأمر مغلق أو ملغي',
            'Cannot add costs to a completed or cancelled work order',
          ),
        );
      }
      await _db
          .into(_db.productionOrderCosts)
          .insert(
            ProductionOrderCostsCompanion.insert(
              id: _uuid.v4(),
              orderId: order.id,
              costType: costType.dbValue,
              description: desc,
              amountMinor: amount.minorUnits,
              moneyAccountId: Value(moneyAccountId),
              expenseId: Value(expenseId),
              createdByUserId: Value(session?.userId ?? createdByUserId),
              createdAt: Value(now),
            ),
          );
      await _recalculateOrderTotals(order, now);
    });
    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> removeCost({
    required String orderId,
    required String costId,
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      final order = await _requireOrder(orderId, merchantId, branchId);
      if (order.status != WorkOrderStatus.draft.dbValue &&
          order.status != WorkOrderStatus.inProgress.dbValue) {
        throw StateError(
          l10n(
            'لا يمكن تعديل تكاليف أمر مغلق أو ملغي',
            'Cannot remove costs from a completed or cancelled work order',
          ),
        );
      }
      await (_db.delete(
        _db.productionOrderCosts,
      )..where((c) => c.id.equals(costId) & c.orderId.equals(order.id))).go();
      await _recalculateOrderTotals(order, now);
    });
    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> completeWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
    required Quantity producedQuantity,
    Quantity? scrapQuantity,
    String? targetWarehouseId,
    String? batchCode,
    DateTime? expiryDate,
    String? notes,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (!producedQuantity.isPositive) {
      throw ArgumentError(
        l10n(
          'الكمية المنتجة السليمة يجب أن تكون أكبر من صفر',
          'Produced good quantity must be greater than zero',
        ),
      );
    }
    final scrap = scrapQuantity ?? Quantity.zero(scale: producedQuantity.scale);
    if (scrap.scale != producedQuantity.scale) {
      throw ArgumentError(
        l10n('سجّل الهالك بوحدة المنتج', 'Use the output unit for scrap'),
      );
    }
    if (scrap.isNegative) {
      throw ArgumentError(
        l10n(
          'كمية الهالك لا يمكن أن تكون سالبة',
          'Scrap quantity cannot be negative',
        ),
      );
    }

    await _gateway.post(
      PostingRequest(
        transactionId: 'wo:$orderId:complete',
        merchantId: merchantId,
        branchId: branchId,
        action: stockMovementAction,
        payloadHash: contentHash({
          'op': 'wo_complete',
          'order_id': orderId,
          'produced': [producedQuantity.rawValue.toString(), producedQuantity.scale],
          'scrap': [scrap.rawValue.toString(), scrap.scale],
          'target_wh': targetWarehouseId,
        }),
      ),
      (context) async {
        final order = await _requireOrder(orderId, merchantId, branchId);
        if (order.status != WorkOrderStatus.inProgress.dbValue) {
          throw StateError(
            l10n(
              'لا يمكن إقفال إلا أمر تشغيل قيد التشغيل',
              'Only in-progress work orders can be completed',
            ),
          );
        }

        final totals = await _computeOrderTotals(order);
        final totalCostMinor = totals.materialCost + totals.overheadCost;
        final totalValue =
            totals.materialValue +
            StockValuation.fromMinorUnits(totals.overheadCost);
        final unitCostMinor = StockValuation.unitCostMinor(
          totalValue,
          BigInt.from(producedQuantity.rawValue),
          producedQuantity.scale,
        );

        final outputStock = await StockQuantity.load(
          _db,
          merchantId: merchantId,
          branchId: branchId,
          productId: order.outputProductId,
        );
        if (!outputStock.product.isActive ||
            !outputStock.product.trackStock ||
            outputStock.unit.id != order.outputUnitId) {
          throw StateError(
            l10n(
              'راجع المنتج التام ووحدته',
              'Review the finished product and unit',
            ),
          );
        }
        final change = outputStock.valueChange(
          producedQuantity,
          valueDelta: totalValue,
        );
        final resolvedTargetWh = targetWarehouseId ?? order.targetWarehouseId;
        final now = DateTime.now().toUtc();

        final level = StockLevelEntry(
          id: outputStock.level?.id ?? _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: outputStock.product.id,
          currentQuantityValue: change.quantityRaw,
          quantityScale: producedQuantity.scale,
          inventoryValue: change.inventoryValue,
          needsValuationReview: change.needsReview,
          averageCost:
              change.averageCost(producedQuantity.scale) ?? unitCostMinor,
          lastCost: unitCostMinor,
          updatedAt: now,
        );
        final movement = StockMovementEntry(
          id: _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          productId: outputStock.product.id,
          movementType: StockMovementType.productionReceipt.toDbString(),
          quantityValue: BigInt.from(producedQuantity.rawValue),
          quantityScale: producedQuantity.scale,
          inventoryValueDelta: totalValue,
          costPrice: unitCostMinor,
          referenceType: 'work_order',
          referenceId: order.id,
          warehouseId: resolvedTargetWh,
          notes: order.orderNumber,
          createdAt: now,
          createdByUserId: context.actorId,
        );
        await _db.into(_db.stockLevels).insertOnConflictUpdate(level);
        await _db.into(_db.stockMovements).insert(movement);

        await (_db.update(_db.products)
              ..where((p) => p.id.equals(outputStock.product.id)))
            .write(
              ProductsCompanion(
                purchaseCost: Value(unitCostMinor),
                updatedAt: Value(now),
              ),
            );

        if (resolvedTargetWh != null) {
          await _creditWarehouse(
            merchantId: merchantId,
            branchId: branchId,
            warehouseId: resolvedTargetWh,
            productId: outputStock.product.id,
            deltaRaw: BigInt.from(producedQuantity.rawValue),
            scale: producedQuantity.scale,
          );
        }

        await (_db.update(_db.productionOrders)
              ..where((o) => o.id.equals(order.id)))
            .write(
              ProductionOrdersCompanion(
                status: Value(WorkOrderStatus.completed.dbValue),
                targetWarehouseId: Value(resolvedTargetWh),
                producedQuantityValue: Value(
                  BigInt.from(producedQuantity.rawValue),
                ),
                producedQuantityScale: Value(producedQuantity.scale),
                scrapQuantityValue: Value(BigInt.from(scrap.rawValue)),
                scrapQuantityScale: Value(scrap.scale),
                materialCostMinor: Value(totals.materialCost),
                overheadCostMinor: Value(totals.overheadCost),
                totalCostMinor: Value(totalCostMinor),
                unitCostMinor: Value(unitCostMinor),
                batchCode: Value(_cleanOptional(batchCode) ?? order.batchCode),
                expiryDate: Value(expiryDate ?? order.expiryDate),
                notes: Value(_cleanOptional(notes) ?? order.notes),
                completedAt: Value(now),
                updatedAt: Value(now),
              ),
            );

        return PostingCommit(
          effectiveAt: now,
          effects: {
            'work_order_complete': {
              'order_id': order.id,
              'order_number': order.orderNumber,
              'produced_qty': producedQuantity.rawValue.toString(),
              'scrap_qty': scrap.rawValue.toString(),
              'total_cost_minor': totalCostMinor,
              'unit_cost_minor': unitCostMinor,
            },
            'stock_movements': [movement.toJson()],
            'stock_levels': [level.toJson()],
          },
        );
      },
    );

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  @override
  Future<WorkOrder> cancelWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
    String? reason,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final existing = await _requireOrder(orderId, merchantId, branchId);
    if (existing.status == WorkOrderStatus.completed.dbValue) {
      throw StateError(
        l10n(
          'لا يمكن إلغاء أمر تشغيل مكتمل',
          'Cannot cancel a completed work order',
        ),
      );
    }
    if (existing.status == WorkOrderStatus.cancelled.dbValue) {
      return (await getWorkOrderById(
        orderId,
        merchantId: merchantId,
        branchId: branchId,
      ))!;
    }

    final cleanReason = _cleanOptional(reason);
    final mergedNotes = cleanReason == null
        ? existing.notes
        : (existing.notes == null || existing.notes!.isEmpty
              ? cleanReason
              : '${existing.notes}\n$cleanReason');

    if (existing.status == WorkOrderStatus.draft.dbValue) {
      await (_db.update(_db.productionOrders)
            ..where((o) => o.id.equals(existing.id)))
          .write(
            ProductionOrdersCompanion(
              status: Value(WorkOrderStatus.cancelled.dbValue),
              notes: Value(mergedNotes),
              updatedAt: Value(DateTime.now().toUtc()),
            ),
          );
      return (await getWorkOrderById(
        orderId,
        merchantId: merchantId,
        branchId: branchId,
      ))!;
    }

    await _gateway.post(
      PostingRequest(
        transactionId: 'wo:$orderId:cancel',
        merchantId: merchantId,
        branchId: branchId,
        action: stockMovementAction,
        payloadHash: contentHash({
          'op': 'wo_cancel',
          'order_id': orderId,
          'reason': cleanReason,
        }),
      ),
      (context) async {
        final order = await _requireOrder(orderId, merchantId, branchId);
        final materials = await (_db.select(
          _db.productionOrderMaterials,
        )..where((m) => m.orderId.equals(order.id))).get();
        final now = DateTime.now().toUtc();
        final movements = <StockMovementEntry>[];
        final levels = <StockLevelEntry>[];
        final values = await _materialValues(order);

        for (final mat in materials) {
          final netIssued = mat.issuedQuantityValue - mat.returnedQuantityValue;
          if (netIssued <= BigInt.zero) continue;

          final qty = Quantity(
            netIssued.toInt(),
            scale: mat.issuedQuantityScale,
          );
          final returnValue =
              values[mat.materialProductId] ??
              StockValuation.fromMinorUnits(mat.totalCostMinor);
          final stock = await StockQuantity.load(
            _db,
            merchantId: merchantId,
            branchId: branchId,
            productId: mat.materialProductId,
          );
          final change = stock.valueChange(qty, valueDelta: returnValue);
          final level = StockLevelEntry(
            id: stock.level?.id ?? _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            productId: stock.product.id,
            currentQuantityValue: change.quantityRaw,
            quantityScale: qty.scale,
            inventoryValue: change.inventoryValue,
            needsValuationReview: change.needsReview,
            averageCost: change.averageCost(qty.scale) ?? mat.unitCostSnapshot,
            lastCost: stock.level?.lastCost ?? mat.unitCostSnapshot,
            updatedAt: now,
          );
          final movement = StockMovementEntry(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            productId: stock.product.id,
            movementType: StockMovementType.productionReturn.toDbString(),
            quantityValue: netIssued,
            quantityScale: qty.scale,
            inventoryValueDelta: returnValue,
            costPrice: mat.unitCostSnapshot,
            referenceType: 'work_order',
            referenceId: order.id,
            warehouseId: mat.warehouseId ?? order.sourceWarehouseId,
            notes: '${order.orderNumber} (cancelled)',
            createdAt: now,
            createdByUserId: context.actorId,
          );
          await _db.into(_db.stockLevels).insertOnConflictUpdate(level);
          await _db.into(_db.stockMovements).insert(movement);
          levels.add(level);
          movements.add(movement);

          final whId = mat.warehouseId ?? order.sourceWarehouseId;
          if (whId != null) {
            await _creditWarehouse(
              merchantId: merchantId,
              branchId: branchId,
              warehouseId: whId,
              productId: stock.product.id,
              deltaRaw: netIssued,
              scale: qty.scale,
            );
          }

          await (_db.update(_db.productionOrderMaterials)
                ..where((m) => m.id.equals(mat.id)))
              .write(
                ProductionOrderMaterialsCompanion(
                  returnedQuantityValue: Value(mat.issuedQuantityValue),
                  totalCostMinor: const Value(0),
                ),
              );
        }

        await (_db.update(_db.productionOrders)
              ..where((o) => o.id.equals(order.id)))
            .write(
              ProductionOrdersCompanion(
                status: Value(WorkOrderStatus.cancelled.dbValue),
                materialCostMinor: const Value(0),
                totalCostMinor: Value(order.overheadCostMinor),
                notes: Value(mergedNotes),
                updatedAt: Value(now),
              ),
            );

        return PostingCommit(
          effectiveAt: now,
          effects: {
            'work_order_cancel': {
              'order_id': order.id,
              'reason': cleanReason,
            },
            'stock_movements': [for (final m in movements) m.toJson()],
            'stock_levels': [for (final l in levels) l.toJson()],
          },
        );
      },
    );

    return (await getWorkOrderById(
      orderId,
      merchantId: merchantId,
      branchId: branchId,
    ))!;
  }

  Future<void> _requireManufacturingEnabled(String merchantId) async {
    final merchant = await (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(merchantId))).getSingle();
    final settings = await (_db.select(
      _db.merchantSettings,
    )..where((s) => s.merchantId.equals(merchantId))).getSingleOrNull();
    final enabled =
        merchant.businessPreset == BusinessPreset.factoryOperations.code ||
        (settings?.manufacturingEnabled ?? false);
    if (!enabled) {
      throw StateError(
        l10n(
          'أوامر التشغيل متاحة فقط عند تفعيل التصنيع من الإعدادات أو نشاط المصنع.',
          'Work orders require manufacturing to be enabled in settings or a factory profile.',
        ),
      );
    }
  }

  Future<ProductionOrderEntry> _requireOrder(
    String orderId,
    String merchantId,
    String branchId,
  ) async {
    final order =
        await (_db.select(_db.productionOrders)..where(
              (o) =>
                  o.id.equals(orderId) &
                  o.merchantId.equals(merchantId) &
                  o.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    if (order == null) {
      throw StateError(
        l10n('أمر التشغيل غير موجود', 'Work order not found'),
      );
    }
    return order;
  }

  Future<WarehouseEntry> _requireWarehouse(
    String warehouseId,
    String merchantId,
    String branchId,
  ) async {
    final row =
        await (_db.select(_db.warehouses)..where(
              (w) =>
                  w.id.equals(warehouseId) &
                  w.merchantId.equals(merchantId) &
                  w.branchId.equals(branchId) &
                  w.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (row == null) {
      throw StateError(
        l10n(
          'المخزن المحدد غير متاح أو غير نشط',
          'Selected warehouse is unavailable or inactive',
        ),
      );
    }
    return row;
  }

  Future<void> _creditWarehouse({
    required String merchantId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required BigInt deltaRaw,
    required int scale,
  }) async {
    await _requireWarehouse(warehouseId, merchantId, branchId);
    final existing =
        await (_db.select(_db.warehouseStockLevels)..where(
              (s) =>
                  s.merchantId.equals(merchantId) &
                  s.branchId.equals(branchId) &
                  s.warehouseId.equals(warehouseId) &
                  s.productId.equals(productId),
            ))
            .getSingleOrNull();
    if (existing != null && existing.quantityScale != scale) {
      throw StateError(
        l10n('راجع وحدة رصيد المخزن', 'Check the warehouse stock unit'),
      );
    }
    final nextRaw = (existing?.currentQuantityValue ?? BigInt.zero) + deltaRaw;
    await _db
        .into(_db.warehouseStockLevels)
        .insertOnConflictUpdate(
          WarehouseStockLevelsCompanion.insert(
            id: existing?.id ?? _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            warehouseId: warehouseId,
            productId: productId,
            currentQuantityValue: Value(nextRaw),
            quantityScale: Value(scale),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  // The ledger preserves fractions of a minor unit that the UI totals round.
  // For older unvalued lines keep the stored estimate for the whole material.
  Future<Map<String, BigInt>> _materialValues(
    ProductionOrderEntry order,
  ) async {
    final moves =
        await (_db.select(_db.stockMovements)..where(
              (m) =>
                  m.merchantId.equals(order.merchantId) &
                  m.branchId.equals(order.branchId) &
                  m.referenceType.equals('work_order') &
                  m.referenceId.equals(order.id) &
                  m.movementType.isIn([
                    'production_issue',
                    'production_return',
                  ]),
            ))
            .get();
    final values = <String, BigInt>{};
    final estimated = <String>{};
    for (final move in moves) {
      final delta = move.inventoryValueDelta;
      if (delta == null) {
        estimated.add(move.productId);
      } else {
        values[move.productId] =
            (values[move.productId] ?? BigInt.zero) - delta;
      }
    }
    values.removeWhere((id, _) => estimated.contains(id));
    return values;
  }

  Future<({int materialCost, BigInt materialValue, int overheadCost})>
  _computeOrderTotals(ProductionOrderEntry order) async {
    final orderId = order.id;
    final mats = await (_db.select(
      _db.productionOrderMaterials,
    )..where((m) => m.orderId.equals(orderId))).get();
    final costs = await (_db.select(
      _db.productionOrderCosts,
    )..where((c) => c.orderId.equals(orderId))).get();
    final values = await _materialValues(order);
    final materialValue = mats.fold<BigInt>(
      BigInt.zero,
      (sum, mat) =>
          sum +
          (values[mat.materialProductId] ??
              StockValuation.fromMinorUnits(mat.totalCostMinor)),
    );
    final overheadCost = costs.fold<int>(0, (s, c) => s + c.amountMinor);
    return (
      materialCost: StockValuation.toMinorUnits(materialValue),
      materialValue: materialValue,
      overheadCost: overheadCost,
    );
  }

  Future<void> _recalculateOrderTotals(
    ProductionOrderEntry order,
    DateTime now,
  ) async {
    final orderId = order.id;
    final totals = await _computeOrderTotals(order);
    await (_db.update(
      _db.productionOrders,
    )..where((o) => o.id.equals(orderId))).write(
      ProductionOrdersCompanion(
        materialCostMinor: Value(totals.materialCost),
        overheadCostMinor: Value(totals.overheadCost),
        totalCostMinor: Value(totals.materialCost + totals.overheadCost),
        updatedAt: Value(now),
      ),
    );
  }

  Future<String> _nextOrderNumber(String merchantId, String branchId) async {
    final last =
        await (_db.select(_db.productionOrders)
              ..where(
                (o) =>
                    o.merchantId.equals(merchantId) &
                    o.branchId.equals(branchId),
              )
              ..orderBy([
                (o) => OrderingTerm.desc(o.createdAt),
                (o) => OrderingTerm.desc(o.rowId),
              ])
              ..limit(1))
            .getSingleOrNull();
    var next = 1;
    if (last != null) {
      final match = RegExp(r'(\d+)$').firstMatch(last.orderNumber);
      if (match != null) {
        final parsed = int.tryParse(match.group(1)!);
        if (parsed != null) next = parsed + 1;
      }
    }
    return 'WO-${next.toString().padLeft(4, '0')}';
  }

  String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<List<WorkOrder>> _hydrateOrders(
    String merchantId,
    String branchId,
    List<ProductionOrderEntry> rows,
  ) async {
    if (rows.isEmpty) return const [];
    final currency = await resolveMerchantCurrency(_db, merchantId);
    final orderIds = rows.map((r) => r.id).toList();
    final bomIds = rows
        .map((r) => r.bomId)
        .whereType<String>()
        .toSet();
    final whIds = <String>{
      for (final r in rows)
        if (r.sourceWarehouseId != null) r.sourceWarehouseId!,
      for (final r in rows)
        if (r.targetWarehouseId != null) r.targetWarehouseId!,
    };

    final matRows = await (_db.select(
      _db.productionOrderMaterials,
    )..where((m) => m.orderId.isIn(orderIds))).get();
    final costRows = await (_db.select(
      _db.productionOrderCosts,
    )..where((c) => c.orderId.isIn(orderIds))).get();

    final productIds = <String>{
      for (final r in rows) r.outputProductId,
      for (final m in matRows) m.materialProductId,
    };
    final unitIds = <String>{
      for (final r in rows) r.outputUnitId,
      for (final m in matRows) m.unitId,
    };

    final products = productIds.isEmpty
        ? const <ProductEntry>[]
        : await (_db.select(_db.products)..where(
                (p) =>
                    p.id.isIn(productIds) &
                    p.merchantId.equals(merchantId) &
                    p.branchId.equals(branchId),
              ))
              .get();
    final units = unitIds.isEmpty
        ? const <UnitEntry>[]
        : await (_db.select(_db.units)..where(
                (u) =>
                    u.id.isIn(unitIds) &
                    u.merchantId.equals(merchantId) &
                    u.branchId.equals(branchId),
              ))
              .get();
    final boms = bomIds.isEmpty
        ? const <BomEntry>[]
        : await (_db.select(_db.billOfMaterials)..where(
                (b) =>
                    b.id.isIn(bomIds) &
                    b.merchantId.equals(merchantId) &
                    b.branchId.equals(branchId),
              ))
              .get();
    final warehouses = whIds.isEmpty
        ? const <WarehouseEntry>[]
        : await (_db.select(_db.warehouses)..where(
                (w) =>
                    w.id.isIn(whIds) &
                    w.merchantId.equals(merchantId) &
                    w.branchId.equals(branchId),
              ))
              .get();
    final stocks = productIds.isEmpty
        ? const <StockLevelEntry>[]
        : await (_db.select(_db.stockLevels)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.productId.isIn(productIds),
              ))
              .get();

    final productsById = {for (final p in products) p.id: p};
    final unitsById = {for (final u in units) u.id: u};
    final bomsById = {for (final b in boms) b.id: b};
    final whById = {for (final w in warehouses) w.id: w};
    final stockByProduct = {for (final s in stocks) s.productId: s};

    final matsByOrder = <String, List<WorkOrderMaterial>>{};
    for (final m in matRows) {
      final prod = productsById[m.materialProductId];
      final unit = unitsById[m.unitId];
      final stock = stockByProduct[m.materialProductId];
      matsByOrder
          .putIfAbsent(m.orderId, () => [])
          .add(
            WorkOrderMaterial(
              id: m.id,
              orderId: m.orderId,
              materialProductId: m.materialProductId,
              materialProductName: prod?.name,
              unitId: m.unitId,
              unitSymbol: unit?.symbol,
              warehouseId: m.warehouseId,
              plannedQuantity: Quantity(
                m.plannedQuantityValue.toInt(),
                scale: m.plannedQuantityScale,
              ),
              issuedQuantity: Quantity(
                m.issuedQuantityValue.toInt(),
                scale: m.issuedQuantityScale,
              ),
              returnedQuantity: Quantity(
                m.returnedQuantityValue.toInt(),
                scale: m.returnedQuantityScale,
              ),
              unitCostSnapshot: Money(m.unitCostSnapshot, currency: currency),
              totalCost: Money(m.totalCostMinor, currency: currency),
              availableStock: stock == null
                  ? Quantity.zero(scale: m.plannedQuantityScale)
                  : Quantity(
                      stock.currentQuantityValue.toInt(),
                      scale: stock.quantityScale,
                    ),
              createdAt: m.createdAt,
            ),
          );
    }

    final costsByOrder = <String, List<WorkOrderCost>>{};
    for (final c in costRows) {
      costsByOrder
          .putIfAbsent(c.orderId, () => [])
          .add(
            WorkOrderCost(
              id: c.id,
              orderId: c.orderId,
              costType: WorkOrderCostType.fromDb(c.costType),
              description: c.description,
              amount: Money(c.amountMinor, currency: currency),
              moneyAccountId: c.moneyAccountId,
              expenseId: c.expenseId,
              createdByUserId: c.createdByUserId,
              createdAt: c.createdAt,
            ),
          );
    }

    return rows.map((row) {
      final outProd = productsById[row.outputProductId];
      final outUnit = unitsById[row.outputUnitId];
      return WorkOrder(
        id: row.id,
        merchantId: row.merchantId,
        branchId: row.branchId,
        orderNumber: row.orderNumber,
        bomId: row.bomId,
        bomName: row.bomId == null ? null : bomsById[row.bomId!]?.name,
        outputProductId: row.outputProductId,
        outputProductName: outProd?.name,
        outputUnitId: row.outputUnitId,
        outputUnitSymbol: outUnit?.symbol,
        sourceWarehouseId: row.sourceWarehouseId,
        sourceWarehouseName: row.sourceWarehouseId == null
            ? null
            : whById[row.sourceWarehouseId!]?.name,
        targetWarehouseId: row.targetWarehouseId,
        targetWarehouseName: row.targetWarehouseId == null
            ? null
            : whById[row.targetWarehouseId!]?.name,
        plannedQuantity: Quantity(
          row.plannedQuantityValue.toInt(),
          scale: row.plannedQuantityScale,
        ),
        producedQuantity: Quantity(
          row.producedQuantityValue.toInt(),
          scale: row.producedQuantityScale,
        ),
        scrapQuantity: Quantity(
          row.scrapQuantityValue.toInt(),
          scale: row.scrapQuantityScale,
        ),
        status: WorkOrderStatus.fromDb(row.status),
        materialCost: Money(row.materialCostMinor, currency: currency),
        overheadCost: Money(row.overheadCostMinor, currency: currency),
        totalCost: Money(row.totalCostMinor, currency: currency),
        unitCost: Money(row.unitCostMinor, currency: currency),
        batchCode: row.batchCode,
        expiryDate: row.expiryDate,
        startedAt: row.startedAt,
        completedAt: row.completedAt,
        notes: row.notes,
        createdByUserId: row.createdByUserId,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        materials: matsByOrder[row.id] ?? const [],
        costs: costsByOrder[row.id] ?? const [],
      );
    }).toList();
  }
}
