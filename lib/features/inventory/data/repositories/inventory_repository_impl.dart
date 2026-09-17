import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/models/stock_movement.dart';
import '../../domain/repositories/inventory_repository.dart';

class InventoryRepositoryImpl implements InventoryRepository {
  final AppDatabase _db;
  static const _uuid = Uuid();

  InventoryRepositoryImpl(this._db);

  @override
  Future<List<StockLevel>> getStockLevels(String branchId, {String? query, String? categoryId}) async {
    final q = _db.select(_db.stockLevels).join([
      innerJoin(_db.products, _db.products.id.equalsExp(_db.stockLevels.productId)),
      innerJoin(_db.units, _db.units.id.equalsExp(_db.products.baseUnitId)),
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
      final sl = row.readTable(_db.stockLevels);
      return StockLevel(
        id: sl.id,
        merchantId: sl.merchantId,
        branchId: sl.branchId,
        productId: sl.productId,
        currentQuantity: Quantity(sl.currentQuantityValue.toInt(), scale: sl.quantityScale),
        averageCost: Money(sl.averageCost),
        lastCost: Money(sl.lastCost),
        updatedAt: sl.updatedAt,
      );
    }).toList();
  }

  @override
  Future<StockLevel?> getStockLevel(String branchId, String productId) async {
    final row = await (_db.select(_db.stockLevels)
          ..where((t) => t.branchId.equals(branchId) & t.productId.equals(productId)))
        .getSingleOrNull();

    if (row == null) return null;

    return StockLevel(
      id: row.id,
      merchantId: row.merchantId,
      branchId: row.branchId,
      productId: row.productId,
      currentQuantity: Quantity(row.currentQuantityValue.toInt(), scale: row.quantityScale),
      averageCost: Money(row.averageCost),
      lastCost: Money(row.lastCost),
      updatedAt: row.updatedAt,
    );
  }

  @override
  Future<List<StockMovement>> getMovements(String branchId, {String? productId, int limit = 50}) async {
    final q = _db.select(_db.stockMovements)..where((t) => t.branchId.equals(branchId));

    if (productId != null) {
      q.where((t) => t.productId.equals(productId));
    }

    q
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);

    final rows = await q.get();
    return rows.map((r) => StockMovement(
          id: r.id,
          merchantId: r.merchantId,
          branchId: r.branchId,
          productId: r.productId,
          movementType: StockMovementType.fromString(r.movementType),
          quantity: Quantity(r.quantityValue.abs().toInt(), scale: r.quantityScale),
          costPrice: Money(r.costPrice),
          referenceType: r.referenceType,
          referenceId: r.referenceId,
          notes: r.notes,
          createdAt: r.createdAt,
          createdByUserId: r.createdByUserId,
        )).toList();
  }

  @override
  Future<StockMovement> recordMovement(StockMovement movement) async {
    final now = DateTime.now();

    await _db.transaction(() async {
      final currentLevel = await (_db.select(_db.stockLevels)
            ..where((t) => t.branchId.equals(movement.branchId) & t.productId.equals(movement.productId)))
          .getSingleOrNull();

      final int currentQty = currentLevel?.currentQuantityValue.toInt() ?? 0;
      final int oldAvg = currentLevel?.averageCost ?? movement.costPrice.minorUnits;
      final int scale = movement.quantity.scale;

      int newQty = currentQty;
      int newAvg = oldAvg;

      if (movement.movementType.isIncrement) {
        newQty = currentQty + movement.quantity.rawValue;
        if (newQty > 0) {
          final totalCost = (currentQty * oldAvg) + (movement.quantity.rawValue * movement.costPrice.minorUnits);
          newAvg = totalCost ~/ newQty;
        }
      } else {
        newQty = currentQty - movement.quantity.rawValue;
      }

      await _db.into(_db.stockLevels).insertOnConflictUpdate(
            StockLevelsCompanion.insert(
              id: currentLevel?.id ?? _uuid.v4(),
              merchantId: movement.merchantId,
              branchId: movement.branchId,
              productId: movement.productId,
              currentQuantityValue: BigInt.from(newQty),
              quantityScale: Value(scale),
              averageCost: Value(newAvg),
              lastCost: Value(movement.costPrice.minorUnits),
              updatedAt: Value(now),
            ),
          );

      final signedRaw = movement.movementType.isDecrement ? -movement.quantity.rawValue : movement.quantity.rawValue;
      await _db.into(_db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: movement.id.isEmpty ? _uuid.v4() : movement.id,
              merchantId: movement.merchantId,
              branchId: movement.branchId,
              productId: movement.productId,
              movementType: movement.movementType.toDbString(),
              quantityValue: BigInt.from(signedRaw),
              quantityScale: movement.quantity.scale,
              costPrice: movement.costPrice.minorUnits,
              referenceType: Value(movement.referenceType),
              referenceId: Value(movement.referenceId),
              notes: Value(movement.notes),
              createdAt: Value(movement.createdAt),
              createdByUserId: Value(movement.createdByUserId),
            ),
          );

      // Enqueue into sync outbox
      await _db.into(_db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: _uuid.v4(),
              merchantId: movement.merchantId,
              branchId: Value(movement.branchId),
              entityType: 'stock_movement',
              entityId: movement.id.isEmpty ? _uuid.v4() : movement.id,
              operation: 'insert',
              payload: '{"productId":"${movement.productId}","movementType":"${movement.movementType.toDbString()}","quantity":${movement.quantity.rawValue},"cost":${movement.costPrice.minorUnits}}',
              createdAt: movement.createdAt,
            ),
          );
    });

    return movement;
  }

  @override
  Future<StockMovement> adjustStock({
    required String branchId,
    required String productId,
    required Quantity actualQuantity,
    required String reason,
    required String userId,
  }) async {
    final current = await getStockLevel(branchId, productId);
    final currentRaw = current?.currentQuantity.rawValue ?? 0;
    final scale = actualQuantity.scale;
    final delta = actualQuantity.rawValue - currentRaw;

    final merchantId = current?.merchantId ?? (await _db.select(_db.merchants).getSingle()).id;
    final cost = current?.averageCost ?? const Money(0);
    final now = DateTime.now();

    final movementType = delta >= 0 ? StockMovementType.adjustmentIn : StockMovementType.adjustmentOut;
    final absDelta = delta.abs();

    final movement = StockMovement(
      id: _uuid.v4(),
      merchantId: merchantId,
      branchId: branchId,
      productId: productId,
      movementType: movementType,
      quantity: Quantity(absDelta, scale: scale),
      costPrice: cost,
      referenceType: 'stock_adjustment',
      notes: reason,
      createdAt: now,
      createdByUserId: userId,
    );

    await _db.transaction(() async {
      await recordMovement(movement);

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(userId),
              action: 'STOCK_ADJUSTMENT',
              entityType: 'product',
              entityId: productId,
              detailsJson: Value('تسوية مخزون الصنف $productId من $currentRaw إلى ${actualQuantity.rawValue}. السبب: $reason'),
            ),
          );
    });

    return movement;
  }

  @override
  Future<StockMovement> recordDamage({
    required String branchId,
    required String productId,
    required Quantity damagedQuantity,
    required String reason,
    required String userId,
  }) async {
    final current = await getStockLevel(branchId, productId);
    final merchantId = current?.merchantId ?? (await _db.select(_db.merchants).getSingle()).id;
    final cost = current?.averageCost ?? const Money(0);
    final now = DateTime.now();

    final movement = StockMovement(
      id: _uuid.v4(),
      merchantId: merchantId,
      branchId: branchId,
      productId: productId,
      movementType: StockMovementType.damage,
      quantity: damagedQuantity,
      costPrice: cost,
      referenceType: 'damage_report',
      notes: reason,
      createdAt: now,
      createdByUserId: userId,
    );

    await _db.transaction(() async {
      await recordMovement(movement);

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(userId),
              action: 'STOCK_DAMAGE',
              entityType: 'product',
              entityId: productId,
              detailsJson: Value('تسجيل تالف للصنف $productId بكمية ${damagedQuantity.rawValue}. السبب: $reason'),
            ),
          );
    });

    return movement;
  }

  @override
  Future<Money> getTotalInventoryValuation(String branchId) async {
    final levels = await getStockLevels(branchId);
    int totalMinor = 0;
    for (final level in levels) {
      totalMinor += level.totalValuation.minorUnits;
    }
    return Money(totalMinor);
  }
}
