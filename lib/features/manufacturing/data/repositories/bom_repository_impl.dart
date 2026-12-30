import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/services/bom_cost_calculator.dart';

class BomRepositoryImpl implements BomRepository {
  BomRepositoryImpl(this._db, {this._authorizer});

  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  @override
  Future<List<BillOfMaterial>> getBoms({
    required String merchantId,
    required String branchId,
    String? outputProductId,
    bool includeInactive = false,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.billOfMaterials)
      ..where(
        (b) => b.merchantId.equals(merchantId) & b.branchId.equals(branchId),
      );
    if (outputProductId != null) {
      query.where((b) => b.outputProductId.equals(outputProductId));
    }
    if (!includeInactive) {
      query.where((b) => b.isActive.equals(true));
    }
    query.orderBy([
      (b) => OrderingTerm.desc(b.isActive),
      (b) => OrderingTerm.desc(b.updatedAt),
      (b) => OrderingTerm.desc(b.version),
    ]);
    final rows = await query.get();
    return _hydrateBoms(merchantId, branchId, rows);
  }

  @override
  Future<BillOfMaterial?> getBomById(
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
        await (_db.select(_db.billOfMaterials)..where(
              (b) =>
                  b.id.equals(id) &
                  b.merchantId.equals(merchantId) &
                  b.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return (await _hydrateBoms(merchantId, branchId, [row])).single;
  }

  @override
  Future<BillOfMaterial> saveBom(
    BillOfMaterial bom, {
    bool createNewVersion = false,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: bom.merchantId,
      branchId: bom.branchId,
    );
    final name = bom.name.trim();
    if (name.isEmpty) {
      throw ArgumentError(
        l10n('اسم الوصفة مطلوب', 'BOM name is required'),
      );
    }
    if (!bom.outputQuantity.isPositive) {
      throw ArgumentError(
        l10n(
          'كمية الإنتاج للدفعة يجب أن تكون أكبر من صفر',
          'Batch output quantity must be greater than zero',
        ),
      );
    }
    if (bom.expectedWasteBps < 0 || bom.expectedWasteBps > 10000) {
      throw ArgumentError(
        l10n(
          'نسبة الهالك المتوقع يجب أن تكون بين 0% و 100%',
          'Expected waste percentage must be between 0% and 100%',
        ),
      );
    }
    if (bom.standardOverhead.isNegative) {
      throw ArgumentError(
        l10n(
          'المصاريف الصناعية التقديرية لا يمكن أن تكون سالبة',
          'Standard overhead cannot be negative',
        ),
      );
    }
    if (bom.items.isEmpty) {
      throw ArgumentError(
        l10n(
          'يجب إضافة مكون واحد على الأقل للوصفة',
          'At least one material component is required',
        ),
      );
    }

    final seenMaterials = <String>{};
    for (final item in bom.items) {
      if (item.materialProductId == bom.outputProductId) {
        throw StateError(
          l10n(
            'لا يمكن إضافة المنتج التام كمكوّن لنفسه',
            'Output product cannot be used as its own material',
          ),
        );
      }
      if (!seenMaterials.add(item.materialProductId)) {
        throw ArgumentError(
          l10n(
            'لا يمكن تكرار نفس الخامة داخل نفس الوصفة',
            'Duplicate material component in the same BOM',
          ),
        );
      }
      if (!item.quantity.isPositive) {
        throw ArgumentError(
          l10n(
            'كمية كل مكوّن يجب أن تكون أكبر من صفر',
            'Each material quantity must be greater than zero',
          ),
        );
      }
      if (item.wasteAllowanceBps < 0 || item.wasteAllowanceBps > 10000) {
        throw ArgumentError(
          l10n(
            'نسبة هالك المكوّن يجب أن تكون بين 0% و 100%',
            'Material waste allowance must be between 0% and 100%',
          ),
        );
      }
    }

    final now = DateTime.now();
    final cleanNotes = bom.notes?.trim();

    return _db.transaction(() async {
      final productIds = {bom.outputProductId, ...seenMaterials};
      final products =
          await (_db.select(_db.products)..where(
                (p) =>
                    p.merchantId.equals(bom.merchantId) &
                    p.id.isIn(productIds) &
                    p.branchId.equals(bom.branchId) &
                    p.isActive.equals(true) &
                    p.trackStock.equals(true),
              ))
              .get();
      if (products.length != productIds.length) {
        throw StateError(
          l10n(
            'أحد الأصناف المحددة غير متاح في هذا الفرع',
            'One or more selected products are unavailable in this branch',
          ),
        );
      }

      final unitIds = {
        bom.outputUnitId,
        for (final item in bom.items) item.unitId,
      };
      final units =
          await (_db.select(_db.units)..where(
                (u) =>
                    u.merchantId.equals(bom.merchantId) &
                    u.id.isIn(unitIds) &
                    u.branchId.equals(bom.branchId),
              ))
              .get();
      final unitsById = {for (final u in units) u.id: u};
      final baseUnits = {
        for (final product in products) product.id: product.baseUnitId,
      };
      final outputUnit = unitsById[bom.outputUnitId];
      if (outputUnit == null ||
          baseUnits[bom.outputProductId] != outputUnit.id ||
          outputUnit.scale != bom.outputQuantity.scale) {
        throw ArgumentError(
          l10n(
            'وحدة المنتج التام أو مقياسها غير صالح',
            'Output unit or quantity scale is invalid',
          ),
        );
      }
      for (final item in bom.items) {
        final unit = unitsById[item.unitId];
        if (unit == null ||
            baseUnits[item.materialProductId] != unit.id ||
            unit.scale != item.quantity.scale) {
          throw ArgumentError(
            l10n(
              'وحدة أحد المكونات أو مقياسها غير صالح',
              'Material unit or quantity scale is invalid',
            ),
          );
        }
      }

      final existingRow = bom.id.isEmpty
          ? null
          : await (_db.select(
              _db.billOfMaterials,
            )..where((b) => b.id.equals(bom.id))).getSingleOrNull();
      if (existingRow != null &&
          (existingRow.merchantId != bom.merchantId ||
              existingRow.branchId != bom.branchId)) {
        throw StateError(
          l10n(
            'الوصفة خارج نطاق هذا الفرع',
            'BOM is outside this branch scope',
          ),
        );
      }

      // Check circular dependency across all active BOMs in this branch
      final activeBoms = await (_db.select(_db.billOfMaterials)..where(
            (b) =>
                b.merchantId.equals(bom.merchantId) &
                b.branchId.equals(bom.branchId) &
                b.isActive.equals(true),
          ))
          .get();
      final activeBomIds = activeBoms
          .where((b) => createNewVersion || b.id != bom.id)
          .map((b) => b.id)
          .toList();
      final existingGraph = <String, Set<String>>{};
      if (activeBomIds.isNotEmpty) {
        final existingItems = await (_db.select(
          _db.bomItems,
        )..where((i) => i.bomId.isIn(activeBomIds))).get();
        final outputByBomId = {
          for (final b in activeBoms) b.id: b.outputProductId,
        };
        for (final item in existingItems) {
          final outId = outputByBomId[item.bomId];
          if (outId != null) {
            existingGraph
                .putIfAbsent(outId, () => <String>{})
                .add(item.materialProductId);
          }
        }
      }
      if (BomCostCalculator.hasCircularDependency(
        outputProductId: bom.outputProductId,
        directMaterialIds: seenMaterials,
        existingBomGraph: existingGraph,
      )) {
        throw StateError(
          l10n(
            'لا يمكن حفظ الوصفة لوجود اعتماد دائري بين المكونات',
            'Cannot save BOM: circular dependency detected between materials',
          ),
        );
      }

      final referencedByOrder = existingRow != null &&
          await (_db.select(_db.productionOrders)
                ..where((o) => o.bomId.equals(existingRow.id))
                ..limit(1))
              .getSingleOrNull() !=
              null;

      final shouldSpawnVersion =
          existingRow != null && (createNewVersion || referencedByOrder);
      final targetId = shouldSpawnVersion || bom.id.isEmpty
          ? _uuid.v4()
          : bom.id;

      final sameProductBoms = await (_db.select(_db.billOfMaterials)..where(
            (b) =>
                b.merchantId.equals(bom.merchantId) &
                b.branchId.equals(bom.branchId) &
                b.outputProductId.equals(bom.outputProductId),
          ))
          .get();
      final maxVersion = sameProductBoms.fold<int>(
        0,
        (max, b) => b.version > max ? b.version : max,
      );
      final version = existingRow == null || shouldSpawnVersion
          ? maxVersion + 1
          : existingRow.version;

      if (bom.isActive) {
        await (_db.update(_db.billOfMaterials)..where(
              (b) =>
                  b.merchantId.equals(bom.merchantId) &
                  b.branchId.equals(bom.branchId) &
                  b.outputProductId.equals(bom.outputProductId) &
                  b.id.equals(targetId).not(),
            ))
            .write(
              BillOfMaterialsCompanion(
                isActive: const Value(false),
                updatedAt: Value(now),
              ),
            );
      }

      await _db
          .into(_db.billOfMaterials)
          .insertOnConflictUpdate(
            BillOfMaterialsCompanion.insert(
              id: targetId,
              merchantId: bom.merchantId,
              branchId: bom.branchId,
              outputProductId: bom.outputProductId,
              outputUnitId: bom.outputUnitId,
              outputQuantityValue: BigInt.from(bom.outputQuantity.rawValue),
              outputQuantityScale: Value(bom.outputQuantity.scale),
              version: Value(version),
              name: name,
              expectedWasteBps: Value(bom.expectedWasteBps),
              standardOverheadMinor: Value(bom.standardOverhead.minorUnits),
              isActive: Value(bom.isActive),
              notes: Value(
                cleanNotes == null || cleanNotes.isEmpty ? null : cleanNotes,
              ),
              createdAt: Value(
                shouldSpawnVersion ? now : (existingRow?.createdAt ?? now),
              ),
              updatedAt: Value(now),
            ),
          );

      await (_db.delete(
        _db.bomItems,
      )..where((i) => i.bomId.equals(targetId))).go();
      for (final item in bom.items) {
        final itemNotes = item.notes?.trim();
        await _db
            .into(_db.bomItems)
            .insert(
              BomItemsCompanion.insert(
                id: shouldSpawnVersion || item.id.isEmpty
                    ? _uuid.v4()
                    : item.id,
                bomId: targetId,
                materialProductId: item.materialProductId,
                unitId: item.unitId,
                quantityValue: BigInt.from(item.quantity.rawValue),
                quantityScale: Value(item.quantity.scale),
                wasteAllowanceBps: Value(item.wasteAllowanceBps),
                notes: Value(
                  itemNotes == null || itemNotes.isEmpty ? null : itemNotes,
                ),
              ),
            );
      }

      final saved = await (_db.select(
        _db.billOfMaterials,
      )..where((b) => b.id.equals(targetId))).getSingle();
      return (await _hydrateBoms(bom.merchantId, bom.branchId, [saved])).single;
    });
  }

  @override
  Future<void> archiveBom(
    String id, {
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageManufacturing,
      merchantId: merchantId,
      branchId: branchId,
    );
    await (_db.update(_db.billOfMaterials)..where(
          (b) =>
              b.id.equals(id) &
              b.merchantId.equals(merchantId) &
              b.branchId.equals(branchId),
        ))
        .write(
          BillOfMaterialsCompanion(
            isActive: const Value(false),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  @override
  Future<BomCostEstimate> estimateBomCost(
    String bomId, {
    required String merchantId,
    required String branchId,
  }) async {
    final bom = await getBomById(
      bomId,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (bom == null) {
      throw StateError(l10n('الوصفة غير موجودة', 'BOM not found'));
    }
    return BomCostCalculator.estimate(
      bom,
      currency: bom.standardOverhead.currency,
    );
  }

  Future<List<BillOfMaterial>> _hydrateBoms(
    String merchantId,
    String branchId,
    List<BomEntry> rows,
  ) async {
    if (rows.isEmpty) return const [];
    final currency = await resolveMerchantCurrency(_db, merchantId);
    final bomIds = rows.map((r) => r.id).toList();
    final itemRows = await (_db.select(
      _db.bomItems,
    )..where((i) => i.bomId.isIn(bomIds))).get();

    final productIds = <String>{
      for (final r in rows) r.outputProductId,
      for (final i in itemRows) i.materialProductId,
    };
    final unitIds = <String>{
      for (final r in rows) r.outputUnitId,
      for (final i in itemRows) i.unitId,
    };

    final products = productIds.isEmpty
        ? const <ProductEntry>[]
        : await (_db.select(
            _db.products,
          )..where((p) => p.id.isIn(productIds) &
              p.merchantId.equals(merchantId) & p.branchId.equals(branchId))).get();
    final units = unitIds.isEmpty
        ? const <UnitEntry>[]
        : await (_db.select(_db.units)..where((u) => u.id.isIn(unitIds) &
              u.merchantId.equals(merchantId) & u.branchId.equals(branchId))).get();
    final stockLevels = productIds.isEmpty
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
    final stockByProductId = {for (final s in stockLevels) s.productId: s};

    final itemsByBom = <String, List<BomItem>>{};
    for (final item in itemRows) {
      final mat = productsById[item.materialProductId];
      final unit = unitsById[item.unitId];
      final stock = stockByProductId[item.materialProductId];
      final unitCostMinor = (stock != null && stock.averageCost > 0)
          ? stock.averageCost
          : (mat?.purchaseCost ?? 0);
      itemsByBom
          .putIfAbsent(item.bomId, () => [])
          .add(
            BomItem(
              id: item.id,
              bomId: item.bomId,
              materialProductId: item.materialProductId,
              materialProductName: mat?.name,
              unitId: item.unitId,
              unitSymbol: unit?.symbol,
              quantity: Quantity(
                item.quantityValue.toInt(),
                scale: item.quantityScale,
              ),
              wasteAllowanceBps: item.wasteAllowanceBps,
              notes: item.notes,
              materialUnitCost: Money(unitCostMinor, currency: currency),
            ),
          );
    }

    return rows.map((row) {
      final outProduct = productsById[row.outputProductId];
      final outUnit = unitsById[row.outputUnitId];
      return BillOfMaterial(
        id: row.id,
        merchantId: row.merchantId,
        branchId: row.branchId,
        outputProductId: row.outputProductId,
        outputProductName: outProduct?.name,
        outputUnitId: row.outputUnitId,
        outputUnitSymbol: outUnit?.symbol,
        outputQuantity: Quantity(
          row.outputQuantityValue.toInt(),
          scale: row.outputQuantityScale,
        ),
        version: row.version,
        name: row.name,
        expectedWasteBps: row.expectedWasteBps,
        standardOverhead: Money(row.standardOverheadMinor, currency: currency),
        isActive: row.isActive,
        notes: row.notes,
        items: itemsByBom[row.id] ?? const [],
        outputSellingPrice: outProduct == null
            ? null
            : Money(outProduct.defaultSellingPrice, currency: currency),
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
    }).toList();
  }
}
