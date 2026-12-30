import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/warehouse.dart';
import '../../domain/repositories/warehouse_repository.dart';

class WarehouseRepositoryImpl implements WarehouseRepository {
  WarehouseRepositoryImpl(this._db, {this._authorizer});

  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  @override
  Future<List<Warehouse>> getWarehouses({
    required String merchantId,
    required String branchId,
    bool includeInactive = false,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.warehouses)
      ..where(
        (w) => w.merchantId.equals(merchantId) & w.branchId.equals(branchId),
      )
      ..orderBy([
        (w) => OrderingTerm.desc(w.isDefault),
        (w) => OrderingTerm.asc(w.name),
      ]);
    if (!includeInactive) {
      query.where((w) => w.isActive.equals(true));
    }
    final rows = await query.get();
    return rows.map(_mapWarehouse).toList();
  }

  @override
  Future<void> seedDefaultWarehousesIfEmpty({
    required String merchantId,
    required String branchId,
    bool forManufacturing = false,
  }) => _db.transaction(() async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    final existing =
        await (_db.select(_db.warehouses)
              ..where(
                (w) =>
                    w.merchantId.equals(merchantId) &
                    w.branchId.equals(branchId),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return;

    final now = DateTime.now();
    final defaults = forManufacturing
        ? [
            (
              name: l10n('مخزن الخامات', 'Raw Materials Warehouse'),
              code: 'WH-RAW',
              type: WarehouseType.rawMaterials,
              isDefault: false,
            ),
            (
              name: l10n('مخزن المنتج التام', 'Finished Goods Warehouse'),
              code: 'WH-FIN',
              type: WarehouseType.finishedGoods,
              isDefault: true,
            ),
            (
              name: l10n('مخزن الهالك', 'Scrap Warehouse'),
              code: 'WH-SCR',
              type: WarehouseType.scrap,
              isDefault: false,
            ),
          ]
        : [
            (
              name: l10n('المخزن الرئيسي', 'Main Warehouse'),
              code: 'WH-MAIN',
              type: WarehouseType.general,
              isDefault: true,
            ),
          ];

    for (final entry in defaults) {
      await _db
          .into(_db.warehouses)
          .insert(
            WarehousesCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              name: entry.name,
              code: Value(entry.code),
              warehouseType: Value(entry.type.dbValue),
              isDefault: Value(entry.isDefault),
              isActive: const Value(true),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
  });

  @override
  Future<Warehouse> saveWarehouse(Warehouse warehouse) async {
    await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      merchantId: warehouse.merchantId,
      branchId: warehouse.branchId,
    );
    final name = warehouse.name.trim();
    if (name.isEmpty) {
      throw ArgumentError(
        l10n('اسم المخزن مطلوب', 'Warehouse name is required'),
      );
    }
    final cleanCode = warehouse.code?.trim();
    final id = warehouse.id.isEmpty ? _uuid.v4() : warehouse.id;
    final now = DateTime.now();

    return _db.transaction(() async {
      final existing = await (_db.select(
        _db.warehouses,
      )..where((w) => w.id.equals(id))).getSingleOrNull();
      if (existing != null &&
          (existing.merchantId != warehouse.merchantId ||
              existing.branchId != warehouse.branchId)) {
        throw StateError(
          l10n(
            'المخزن خارج نطاق هذا الفرع',
            'Warehouse is outside this branch scope',
          ),
        );
      }

      final siblings = await (_db.select(_db.warehouses)..where(
            (w) =>
                w.merchantId.equals(warehouse.merchantId) &
                w.branchId.equals(warehouse.branchId),
          ))
          .get();
      final duplicate = siblings.any(
        (s) => s.id != id && s.name.trim().toLowerCase() == name.toLowerCase(),
      );
      if (duplicate) {
        throw StateError(
          l10n(
            'يوجد مخزن آخر بنفس الاسم في هذا الفرع',
            'Another warehouse with this name already exists in this branch',
          ),
        );
      }

      if (existing != null && existing.isActive && !warehouse.isActive) {
        final otherActive = siblings.any((s) => s.id != id && s.isActive);
        if (!otherActive) {
          throw StateError(
            l10n(
              'لا يمكن إيقاف آخر مخزن نشط في الفرع',
              'Cannot deactivate the last active warehouse in this branch',
            ),
          );
        }
      }

      final shouldBeDefault =
          warehouse.isActive &&
          (warehouse.isDefault ||
              !siblings.any((s) => s.id != id && s.isActive && s.isDefault));
      if (shouldBeDefault) {
        await (_db.update(_db.warehouses)..where(
              (w) =>
                  w.merchantId.equals(warehouse.merchantId) &
                  w.branchId.equals(warehouse.branchId) &
                  w.id.equals(id).not(),
            ))
            .write(
              WarehousesCompanion(
                isDefault: const Value(false),
                updatedAt: Value(now),
              ),
            );
      }

      await _db
          .into(_db.warehouses)
          .insertOnConflictUpdate(
            WarehousesCompanion.insert(
              id: id,
              merchantId: warehouse.merchantId,
              branchId: warehouse.branchId,
              name: name,
              code: Value(
                cleanCode == null || cleanCode.isEmpty ? null : cleanCode,
              ),
              warehouseType: Value(warehouse.warehouseType.dbValue),
              isDefault: Value(shouldBeDefault),
              isActive: Value(warehouse.isActive),
              createdAt: Value(existing?.createdAt ?? warehouse.createdAt ?? now),
              updatedAt: Value(now),
            ),
          );

      if (!warehouse.isActive && existing?.isDefault == true) {
        final replacement = siblings.firstWhere(
          (s) => s.id != id && s.isActive,
        );
        await (_db.update(
          _db.warehouses,
        )..where((w) => w.id.equals(replacement.id))).write(
          WarehousesCompanion(
            isDefault: const Value(true),
            updatedAt: Value(now),
          ),
        );
      }
      final saved = await (_db.select(
        _db.warehouses,
      )..where((w) => w.id.equals(id))).getSingle();
      return _mapWarehouse(saved);
    });
  }

  @override
  Future<List<WarehouseStockItem>> getWarehouseStock({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    String? productId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query =
        _db.select(_db.warehouseStockLevels).join([
          innerJoin(
            _db.warehouses,
            _db.warehouses.id.equalsExp(_db.warehouseStockLevels.warehouseId),
          ),
          innerJoin(
            _db.products,
            _db.products.id.equalsExp(_db.warehouseStockLevels.productId),
          ),
          innerJoin(_db.units, _db.units.id.equalsExp(_db.products.baseUnitId)),
        ])..where(
          _db.warehouseStockLevels.merchantId.equals(merchantId) &
              _db.warehouseStockLevels.branchId.equals(branchId) &
              _db.warehouses.merchantId.equals(merchantId) &
              _db.warehouses.branchId.equals(branchId) &
              _db.products.merchantId.equals(merchantId) &
              _db.products.branchId.equals(branchId) &
              _db.units.merchantId.equals(merchantId) &
              _db.units.branchId.equals(branchId),
        );
    if (warehouseId != null) {
      query.where(_db.warehouseStockLevels.warehouseId.equals(warehouseId));
    }
    if (productId != null) {
      query.where(_db.warehouseStockLevels.productId.equals(productId));
    }
    query.orderBy([
      OrderingTerm.asc(_db.warehouses.name),
      OrderingTerm.asc(_db.products.name),
    ]);
    final rows = await query.get();
    return rows.map((row) {
      final level = row.readTable(_db.warehouseStockLevels);
      final warehouse = row.readTable(_db.warehouses);
      final product = row.readTable(_db.products);
      final unit = row.readTable(_db.units);
      return WarehouseStockItem(
        id: level.id,
        merchantId: level.merchantId,
        branchId: level.branchId,
        warehouseId: level.warehouseId,
        warehouseName: warehouse.name,
        productId: level.productId,
        productName: product.name,
        unitSymbol: unit.symbol,
        currentQuantity: Quantity(
          level.currentQuantityValue.toInt(),
          scale: level.quantityScale,
        ),
        updatedAt: level.updatedAt,
      );
    }).toList();
  }

  @override
  Future<void> adjustWarehouseStock({
    required String merchantId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required Quantity delta,
    bool allowNegative = false,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _db.transaction(() async {
      final stock = await StockQuantity.load(
        _db,
        merchantId: merchantId,
        branchId: branchId,
        productId: productId,
      );
      if (!stock.product.trackStock ||
          !stock.product.isActive ||
          stock.unit.scale != delta.scale) {
        throw ArgumentError(
          l10n(
            'راجع الصنف ووحدة المخزون',
            'Check the stock item and its base unit',
          ),
        );
      }
      await _applyStockDelta(
        merchantId: merchantId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: productId,
        deltaRaw: BigInt.from(delta.rawValue),
        scale: delta.scale,
        allowNegative: allowNegative,
      );
    });
  }

  @override
  Future<WarehouseTransfer> transferBetweenWarehouses({
    required String merchantId,
    required String branchId,
    required String fromWarehouseId,
    required String toWarehouseId,
    required String productId,
    required Quantity quantity,
    String? notes,
    String? createdByUserId,
  }) async {
    final session = await _authorizer?.requireCapability(
      AppCapability.manageInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (fromWarehouseId == toWarehouseId) {
      throw ArgumentError(
        l10n(
          'لا يمكن التحويل إلى نفس المخزن',
          'Cannot transfer to the same warehouse',
        ),
      );
    }
    if (!quantity.isPositive) {
      throw ArgumentError(
        l10n(
          'كمية التحويل يجب أن تكون أكبر من صفر',
          'Transfer quantity must be greater than zero',
        ),
      );
    }

    return _db.transaction(() async {
      final fromWarehouse = await _requireActiveWarehouse(
        id: fromWarehouseId,
        merchantId: merchantId,
        branchId: branchId,
      );
      final toWarehouse = await _requireActiveWarehouse(
        id: toWarehouseId,
        merchantId: merchantId,
        branchId: branchId,
      );
      final stock = await StockQuantity.load(
        _db,
        merchantId: merchantId,
        branchId: branchId,
        productId: productId,
      );
      final product = stock.product;
      final unit = stock.unit;
      if (!product.trackStock || !product.isActive) {
        throw StateError(
          l10n('الصنف غير متاح للتحويل', 'Item unavailable for transfer'),
        );
      }
      if (unit.scale != quantity.scale) {
        throw ArgumentError(
          l10n(
            'مقياس الكمية لا يطابق وحدة القياس الأساسية للصنف',
            'Quantity scale does not match product base unit',
          ),
        );
      }

      final settings = await (_db.select(
        _db.merchantSettings,
      )..where((s) => s.merchantId.equals(merchantId))).getSingleOrNull();
      final allowNegative = settings?.allowNegativeStock ?? false;
      final deltaRaw = BigInt.from(quantity.rawValue);

      await _applyStockDelta(
        merchantId: merchantId,
        branchId: branchId,
        warehouseId: fromWarehouse.id,
        productId: productId,
        deltaRaw: -deltaRaw,
        scale: quantity.scale,
        allowNegative: allowNegative,
      );
      await _applyStockDelta(
        merchantId: merchantId,
        branchId: branchId,
        warehouseId: toWarehouse.id,
        productId: productId,
        deltaRaw: deltaRaw,
        scale: quantity.scale,
        allowNegative: true,
      );

      final transferNumber = await _nextTransferNumber(merchantId, branchId);
      final now = DateTime.now();
      final id = _uuid.v4();
      final cleanNotes = notes?.trim();
      await _db
          .into(_db.warehouseTransfers)
          .insert(
            WarehouseTransfersCompanion.insert(
              id: id,
              merchantId: merchantId,
              branchId: branchId,
              transferNumber: transferNumber,
              fromWarehouseId: fromWarehouse.id,
              toWarehouseId: toWarehouse.id,
              productId: productId,
              quantityValue: deltaRaw,
              quantityScale: Value(quantity.scale),
              notes: Value(
                cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes,
              ),
              createdByUserId: Value(session?.userId ?? createdByUserId),
              createdAt: Value(now),
            ),
          );

      return WarehouseTransfer(
        id: id,
        merchantId: merchantId,
        branchId: branchId,
        transferNumber: transferNumber,
        fromWarehouseId: fromWarehouse.id,
        fromWarehouseName: fromWarehouse.name,
        toWarehouseId: toWarehouse.id,
        toWarehouseName: toWarehouse.name,
        productId: product.id,
        productName: product.name,
        unitSymbol: unit.symbol,
        quantity: quantity,
        notes: cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes,
        createdByUserId: session?.userId ?? createdByUserId,
        createdAt: now,
      );
    });
  }

  @override
  Future<List<WarehouseTransfer>> getWarehouseTransfers({
    required String merchantId,
    required String branchId,
    int limit = 50,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewInventory,
      merchantId: merchantId,
      branchId: branchId,
    );
    final fromAlias = _db.alias(_db.warehouses, 'from_wh');
    final toAlias = _db.alias(_db.warehouses, 'to_wh');
    final query =
        _db.select(_db.warehouseTransfers).join([
            innerJoin(
              fromAlias,
              fromAlias.id.equalsExp(_db.warehouseTransfers.fromWarehouseId),
            ),
            innerJoin(
              toAlias,
              toAlias.id.equalsExp(_db.warehouseTransfers.toWarehouseId),
            ),
            innerJoin(
              _db.products,
              _db.products.id.equalsExp(_db.warehouseTransfers.productId),
            ),
            innerJoin(
              _db.units,
              _db.units.id.equalsExp(_db.products.baseUnitId),
            ),
          ])
          ..where(
            _db.warehouseTransfers.merchantId.equals(merchantId) &
                _db.warehouseTransfers.branchId.equals(branchId) &
                fromAlias.merchantId.equals(merchantId) &
                fromAlias.branchId.equals(branchId) &
                toAlias.merchantId.equals(merchantId) &
                toAlias.branchId.equals(branchId) &
                _db.products.merchantId.equals(merchantId) &
                _db.products.branchId.equals(branchId) &
                _db.units.merchantId.equals(merchantId) &
                _db.units.branchId.equals(branchId),
          )
          ..orderBy([OrderingTerm.desc(_db.warehouseTransfers.createdAt)])
          ..limit(limit);
    final rows = await query.get();
    return rows.map((row) {
      final transfer = row.readTable(_db.warehouseTransfers);
      final fromWh = row.readTable(fromAlias);
      final toWh = row.readTable(toAlias);
      final product = row.readTable(_db.products);
      final unit = row.readTable(_db.units);
      return WarehouseTransfer(
        id: transfer.id,
        merchantId: transfer.merchantId,
        branchId: transfer.branchId,
        transferNumber: transfer.transferNumber,
        fromWarehouseId: transfer.fromWarehouseId,
        fromWarehouseName: fromWh.name,
        toWarehouseId: transfer.toWarehouseId,
        toWarehouseName: toWh.name,
        productId: transfer.productId,
        productName: product.name,
        unitSymbol: unit.symbol,
        quantity: Quantity(
          transfer.quantityValue.toInt(),
          scale: transfer.quantityScale,
        ),
        notes: transfer.notes,
        createdByUserId: transfer.createdByUserId,
        createdAt: transfer.createdAt,
      );
    }).toList();
  }

  Future<WarehouseEntry> _requireActiveWarehouse({
    required String id,
    required String merchantId,
    required String branchId,
  }) async {
    final row = await (_db.select(_db.warehouses)..where(
          (w) =>
              w.id.equals(id) &
              w.merchantId.equals(merchantId) &
              w.branchId.equals(branchId),
        ))
        .getSingleOrNull();
    if (row == null || !row.isActive) {
      throw StateError(
        l10n(
          'المخزن المحدد غير متاح أو غير نشط في هذا الفرع',
          'Selected warehouse is unavailable or inactive in this branch',
        ),
      );
    }
    return row;
  }

  Future<void> _applyStockDelta({
    required String merchantId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required BigInt deltaRaw,
    required int scale,
    required bool allowNegative,
  }) async {
    await _requireActiveWarehouse(
      id: warehouseId,
      merchantId: merchantId,
      branchId: branchId,
    );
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
    final currentRaw = existing?.currentQuantityValue ?? BigInt.zero;
    final nextRaw = currentRaw + deltaRaw;
    if (!allowNegative && nextRaw < BigInt.zero) {
      throw StateError(
        l10n(
          'الرصيد المتاح في المخزن غير كافٍ لإتمام العملية',
          'Insufficient stock available in the selected warehouse',
        ),
      );
    }
    final now = DateTime.now();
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
            updatedAt: Value(now),
          ),
        );
  }

  Future<String> _nextTransferNumber(String merchantId, String branchId) async {
    final last =
        await (_db.select(_db.warehouseTransfers)
              ..where(
                (t) =>
                    t.merchantId.equals(merchantId) &
                    t.branchId.equals(branchId),
              )
              ..orderBy([
                (t) => OrderingTerm.desc(t.createdAt),
                (t) => OrderingTerm.desc(t.rowId),
              ])
              ..limit(1))
            .getSingleOrNull();
    var next = 1;
    if (last != null) {
      final match = RegExp(r'(\d+)$').firstMatch(last.transferNumber);
      if (match != null) {
        final parsed = int.tryParse(match.group(1)!);
        if (parsed != null) next = parsed + 1;
      }
    }
    return 'WTR-${next.toString().padLeft(4, '0')}';
  }

  Warehouse _mapWarehouse(WarehouseEntry entry) => Warehouse(
    id: entry.id,
    merchantId: entry.merchantId,
    branchId: entry.branchId,
    name: entry.name,
    code: entry.code,
    warehouseType: WarehouseType.fromDb(entry.warehouseType),
    isDefault: entry.isDefault,
    isActive: entry.isActive,
    createdAt: entry.createdAt,
    updatedAt: entry.updatedAt,
  );
}
