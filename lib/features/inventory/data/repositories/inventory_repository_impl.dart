import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/models/stock_movement.dart';
import '../../domain/repositories/inventory_repository.dart';

class InventoryRepositoryImpl implements InventoryRepository {
  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  InventoryRepositoryImpl(this._db, {this._authorizer});

  @override
  Future<List<StockLevel>> getStockLevels(String branchId, {String? query, String? categoryId}) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      branchId: branchId,
    );
    final q = _db.select(_db.stockLevels).join([
      leftOuterJoin(_db.products, _db.products.id.equalsExp(_db.stockLevels.productId) &
          _db.products.merchantId.equalsExp(_db.stockLevels.merchantId)),
      leftOuterJoin(_db.units, _db.units.id.equalsExp(_db.products.baseUnitId) &
          _db.units.merchantId.equalsExp(_db.stockLevels.merchantId)),
    ])..where(_db.stockLevels.branchId.equals(branchId));

    if (categoryId != null && categoryId.isNotEmpty) {
      q.where(_db.products.categoryId.equals(categoryId));
    }

    if (query != null && query.trim().isNotEmpty) {
      final term = '%${query.trim()}%';
      q.where(_db.products.name.like(term) | _db.products.barcode.equals(query.trim()));
    }

    final rows = await q.get();
    return rows.map((row) {
      return _mapStockLevel(row);
    }).toList();
  }

  @override
  Future<StockLevel?> getStockLevel(String branchId, String productId) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      branchId: branchId,
    );
    final result = await (_db.select(_db.stockLevels).join([
      leftOuterJoin(_db.products, _db.products.id.equalsExp(_db.stockLevels.productId) &
          _db.products.merchantId.equalsExp(_db.stockLevels.merchantId)),
      leftOuterJoin(_db.units, _db.units.id.equalsExp(_db.products.baseUnitId) &
          _db.units.merchantId.equalsExp(_db.stockLevels.merchantId)),
    ])..where(_db.stockLevels.branchId.equals(branchId) &
        _db.stockLevels.productId.equals(productId))).getSingleOrNull();
    if (result == null) return null;
    return _mapStockLevel(result);
  }

  StockLevel _mapStockLevel(TypedResult result) {
    final row = result.readTable(_db.stockLevels);
    final product = result.readTableOrNull(_db.products);
    final unit = result.readTableOrNull(_db.units);
    final baseScale = unit?.scale;
    var quantity = Quantity(row.currentQuantityValue.toInt(), scale: row.quantityScale);
    if (baseScale != null && baseScale > 0 && baseScale != quantity.scale) {
      try {
        quantity = quantity.rescaleExact(baseScale);
      } on ArgumentError {
        // Preserve the recorded amount when legacy data cannot be rescaled exactly.
      }
    }
    return StockLevel(
      id: row.id,
      merchantId: row.merchantId,
      branchId: row.branchId,
      productId: row.productId,
      currentQuantity: quantity,
      averageCost: Money(row.averageCost),
      lastCost: Money(row.lastCost),
      inventoryValue: row.inventoryValue,
      needsValuationReview: row.needsValuationReview ||
          (row.inventoryValue == null && !quantity.isZero),
      needsCatalogReview: product?.branchId != row.branchId ||
          unit?.branchId != row.branchId || unit == null || unit.scale <= 0,
      updatedAt: row.updatedAt,
    );
  }

  @override
  Future<List<StockMovement>> getMovements(String branchId, {String? productId, int limit = 50}) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      branchId: branchId,
    );
    final q = _db.select(_db.stockMovements)..where((t) => t.branchId.equals(branchId));

    if (productId != null) {
      q.where((t) => t.productId.equals(productId));
    }

    q
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);

    final rows = await q.get();
    return rows.map((r) {
      final type = StockMovementType.fromString(r.movementType);
      final value = r.inventoryValueDelta;
      return StockMovement(
          id: r.id,
          merchantId: r.merchantId,
          branchId: r.branchId,
          productId: r.productId,
          movementType: type,
          quantity: Quantity(r.quantityValue.abs().toInt(), scale: r.quantityScale),
          costPrice: Money(r.costPrice),
          inventoryValueChange: type.isValueRevaluation && value != null
              ? Money(StockValuation.toMinorUnits(value.abs()) * value.sign)
              : null,
          referenceType: r.referenceType,
          referenceId: r.referenceId,
          notes: r.notes,
          createdAt: r.createdAt,
          createdByUserId: r.createdByUserId,
        );
    }).toList();
  }

  @override
  Future<StockMovement> recordMovement(StockMovement movement, {bool enqueueLegacy = true}) async {
    await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      merchantId: movement.merchantId,
      branchId: movement.branchId,
    );
    final movementId = movement.id.isEmpty ? _uuid.v4() : movement.id;
    final now = DateTime.now();

    await _db.transaction(() async {
      if (movement.quantity.isNegative ||
          (!movement.movementType.isIncrement && !movement.movementType.isDecrement)) {
        throw ArgumentError('Invalid stock movement');
      }
      final stock = await StockQuantity.load(_db, merchantId: movement.merchantId,
          branchId: movement.branchId, productId: movement.productId);
      if (!stock.product.trackStock) throw StateError('Product does not track stock');
      final currentLevel = stock.level;
      final quantity = stock.normalize(movement.quantity);
      final signed = movement.movementType.isDecrement ? -quantity : quantity;
      final change = _valueMovement(stock, signed, movement);
      final newQty = change.quantityRaw;
      final oldAvg = currentLevel?.averageCost ?? movement.costPrice.minorUnits;
      var newAvg = change.averageCost(quantity.scale);
      if (newAvg == null && movement.movementType.isIncrement &&
          newQty > BigInt.zero && !stock.onHand.isNegative) {
        final totalCost = BigInt.from(stock.onHand.rawValue) * BigInt.from(oldAvg) +
            BigInt.from(quantity.rawValue) * BigInt.from(movement.costPrice.minorUnits);
        newAvg = StockValuation.checkedInt64(totalCost ~/ newQty).toInt();
      }
      if (movement.movementType == StockMovementType.opening) {
        final prior = await (_db.select(_db.stockMovements)
              ..where((t) => t.branchId.equals(movement.branchId) &
                  t.productId.equals(movement.productId))
              ..limit(1)).getSingleOrNull();
        if (currentLevel != null || prior != null) throw StateError('Opening stock already exists');
      }
      await _db.into(_db.stockLevels).insertOnConflictUpdate(
            StockLevelsCompanion.insert(
              id: currentLevel?.id ?? _uuid.v4(),
              merchantId: movement.merchantId,
              branchId: movement.branchId,
              productId: movement.productId,
              currentQuantityValue: newQty,
              quantityScale: Value(quantity.scale),
              averageCost: Value(newAvg ?? oldAvg),
              lastCost: Value(movement.costPrice.minorUnits),
              inventoryValue: Value(change.inventoryValue),
              needsValuationReview: Value(change.needsReview),
              updatedAt: Value(now),
            ),
          );

      final signedRaw = signed.rawValue;
      await _db.into(_db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: movementId,
              merchantId: movement.merchantId,
              branchId: movement.branchId,
              productId: movement.productId,
              movementType: movement.movementType.toDbString(),
              quantityValue: BigInt.from(signedRaw),
              quantityScale: quantity.scale,
              costPrice: movement.costPrice.minorUnits,
              inventoryValueDelta: Value(change.valueDelta),
              referenceType: Value(movement.referenceType),
              referenceId: Value(movement.referenceId),
              notes: Value(movement.notes),
              createdAt: Value(movement.createdAt),
              createdByUserId: Value(movement.createdByUserId),
            ),
          );

      if (enqueueLegacy) {
        await _db.into(_db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: _uuid.v4(),
              merchantId: movement.merchantId,
              branchId: Value(movement.branchId),
              entityType: 'stock_movement',
              entityId: movementId,
              operation: 'insert',
              payload: jsonEncode({
                'productId': movement.productId,
                'movementType': movement.movementType.toDbString(),
                'quantity': quantity.rawValue,
                'quantityScale': quantity.scale,
                'inventoryValueDelta': change.valueDelta?.toString(),
                'referenceType': movement.referenceType,
                'referenceId': movement.referenceId,
                'cost': movement.costPrice.minorUnits,
              }),
              createdAt: movement.createdAt,
            ),
          );
      }
    });

    return movement;
  }

  StockValueChange _valueMovement(
    StockQuantity stock, Quantity signed, StockMovement movement,
  ) {
    if (signed.isNegative) return stock.issue(-signed);
    if (signed.isZero) return stock.valueChange(signed, valueDelta: BigInt.zero);

    if (movement.referenceType == 'stock_adjustment' ||
        movement.referenceType == 'stock_count') {
      final currentValue = stock.carryingValue;
      final gain = currentValue == null || !stock.onHand.isPositive
          ? null
          : StockValuation.roundRatio(
              currentValue * BigInt.from(signed.rawValue),
              BigInt.from(stock.onHand.rawValue),
            );
      return stock.valueChange(signed, valueDelta: gain);
    }
    return stock.valueChange(
      signed, valueDelta: StockValuation.valueAtUnitCost(signed, movement.costPrice.minorUnits),
    );
  }

  @override
  Future<StockMovement> adjustStock({
    required String branchId,
    required String productId,
    required Quantity actualQuantity,
    required String reason,
    required String userId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      branchId: branchId,
    );
    final merchantId = (await (_db.select(_db.branches)..where((b) => b.id.equals(branchId))).getSingle()).merchantId;
    return _db.transaction(() async {
      final stock = await StockQuantity.load(_db, merchantId: merchantId,
          branchId: branchId, productId: productId);
      final actual = stock.normalize(actualQuantity);
      if (actual.isNegative) throw ArgumentError('Actual quantity cannot be negative');
      final delta = BigInt.from(actual.rawValue) - BigInt.from(stock.onHand.rawValue);
      final magnitude = delta.abs();
      if (magnitude > (BigInt.one << 63) - BigInt.one) throw RangeError('Adjustment too large');
      final movement = StockMovement(
        id: _uuid.v4(), merchantId: merchantId, branchId: branchId, productId: productId,
        movementType: delta >= BigInt.zero ? StockMovementType.adjustmentIn : StockMovementType.adjustmentOut,
        quantity: Quantity(magnitude.toInt(), scale: actual.scale),
        costPrice: Money(stock.level?.averageCost ?? 0), referenceType: 'stock_adjustment',
        notes: reason, createdAt: DateTime.now(), createdByUserId: userId,
      );
      await recordMovement(movement);
      await _db.into(_db.auditLogs).insert(AuditLogsCompanion.insert(
        id: _uuid.v4(), merchantId: merchantId, branchId: Value(branchId), userId: Value(userId),
        action: 'STOCK_ADJUSTMENT', entityType: 'product', entityId: productId,
        detailsJson: Value('تسوية مخزون الصنف $productId من ${stock.onHand.rawValue} إلى ${actual.rawValue}. السبب: $reason'),
      ));
      return movement;
    });
  }
  @override
  Future<StockMovement> recordDamage({
    required String branchId,
    required String productId,
    required Quantity damagedQuantity,
    required String reason,
    required String userId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      branchId: branchId,
    );
    if (!damagedQuantity.isPositive) throw ArgumentError('Damage must be positive');
    final merchantId = (await (_db.select(_db.branches)..where((b) => b.id.equals(branchId))).getSingle()).merchantId;
    return _db.transaction(() async {
      final stock = await StockQuantity.load(_db, merchantId: merchantId,
          branchId: branchId, productId: productId);
      final quantity = stock.normalize(damagedQuantity);
      final movement = StockMovement(
        id: _uuid.v4(), merchantId: merchantId, branchId: branchId, productId: productId,
        movementType: StockMovementType.damage, quantity: quantity,
        costPrice: Money(stock.level?.averageCost ?? 0), referenceType: 'damage_report',
        notes: reason, createdAt: DateTime.now(), createdByUserId: userId,
      );
      await recordMovement(movement);
      await _db.into(_db.auditLogs).insert(AuditLogsCompanion.insert(
        id: _uuid.v4(), merchantId: merchantId, branchId: Value(branchId), userId: Value(userId),
        action: 'STOCK_DAMAGE', entityType: 'product', entityId: productId,
        detailsJson: Value('تسجيل تالف للصنف $productId بكمية ${quantity.rawValue}. السبب: $reason'),
      ));
      return movement;
    });
  }
  @override
  Future<Money> getTotalInventoryValuation(String branchId) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      branchId: branchId,
    );
    final levels = await getStockLevels(branchId);
    final totalValue = levels.fold(BigInt.zero,
        (sum, level) => sum + level.displayInventoryValue);
    return Money(StockValuation.toMinorUnits(totalValue));
  }
}
