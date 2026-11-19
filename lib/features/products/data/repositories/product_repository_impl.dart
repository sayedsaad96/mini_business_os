import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../domain/models/category.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_packaging_unit.dart';
import '../../domain/models/unit.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/services/preset_catalog_seeder.dart';

class ProductRepositoryImpl implements ProductRepository {
  final AppDatabase _db;
  static const _uuid = Uuid();

  ProductRepositoryImpl(this._db);

  Future<String?> _getActiveMerchantId() async {
    final merchant = await (_db.select(_db.merchants)..limit(1)).getSingleOrNull();
    return merchant?.id;
  }

  @override
  Future<List<Product>> getProducts({String? query, String? categoryId, String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId();
    if (mId == null) return [];

    final queryExpr = _db.select(_db.products).join([
      innerJoin(_db.units, _db.units.id.equalsExp(_db.products.baseUnitId)),
      leftOuterJoin(_db.categories, _db.categories.id.equalsExp(_db.products.categoryId)),
    ])..where(_db.products.merchantId.equals(mId));

    if (categoryId != null && categoryId.isNotEmpty) {
      queryExpr.where(_db.products.categoryId.equals(categoryId));
    }

    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      queryExpr.where(_db.products.name.like(q) | _db.products.barcode.equals(query.trim()));
    }

    final rows = await queryExpr.get();
    final List<Product> result = [];

    for (final row in rows) {
      final prodEntry = row.readTable(_db.products);
      final unitEntry = row.readTable(_db.units);
      final catEntry = row.readTableOrNull(_db.categories);

      final packRows = await (_db.select(_db.productUnits).join([
        innerJoin(_db.units, _db.units.id.equalsExp(_db.productUnits.unitId)),
      ])..where(_db.productUnits.productId.equals(prodEntry.id))).get();

      final packagingUnits = packRows.map((pr) {
        final pu = pr.readTable(_db.productUnits);
        final u = pr.readTable(_db.units);
        return ProductPackagingUnit(
          id: pu.id,
          productId: pu.productId,
          unit: Unit(
            id: u.id,
            merchantId: u.merchantId,
            name: u.name,
            symbol: u.symbol,
            scale: u.scale,
          ),
          conversionFactor: pu.conversionFactor,
          barcode: pu.barcode,
          sellingPrice: pu.sellingPrice != null ? Money(pu.sellingPrice!) : null,
        );
      }).toList();

      result.add(
        Product(
          id: prodEntry.id,
          merchantId: prodEntry.merchantId,
          name: prodEntry.name,
          sku: prodEntry.sku,
          barcode: prodEntry.barcode,
          categoryId: prodEntry.categoryId,
          categoryName: catEntry?.name,
          baseUnit: Unit(
            id: unitEntry.id,
            merchantId: unitEntry.merchantId,
            name: unitEntry.name,
            symbol: unitEntry.symbol,
            scale: unitEntry.scale,
          ),
          packagingUnits: packagingUnits,
          defaultSellingPrice: Money(prodEntry.defaultSellingPrice),
          purchaseCost: Money(prodEntry.purchaseCost),
          minSellingPrice: prodEntry.minSellingPrice != null ? Money(prodEntry.minSellingPrice!) : null,
          trackStock: prodEntry.trackStock,
          isActive: prodEntry.isActive,
          createdAt: prodEntry.createdAt,
          updatedAt: prodEntry.updatedAt,
        ),
      );
    }

    return result;
  }

  @override
  Future<Product?> getProductById(String id) async {
    final prods = await getProducts();
    final match = prods.where((p) => p.id == id);
    return match.isNotEmpty ? match.first : null;
  }

  @override
  Future<Product?> getProductByBarcode(String barcode, {String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId();
    if (mId == null) return null;

    // First check base product barcode
    final baseProd = await (_db.select(_db.products)
          ..where((t) => t.merchantId.equals(mId) & t.barcode.equals(barcode)))
        .getSingleOrNull();

    if (baseProd != null) {
      final prods = await getProducts(merchantId: mId);
      final match = prods.where((p) => p.id == baseProd.id);
      return match.isNotEmpty ? match.first : null;
    }

    // Then check packaging unit barcode
    final packUnit = await (_db.select(_db.productUnits)..where((t) => t.barcode.equals(barcode))).getSingleOrNull();
    if (packUnit != null) {
      final prods = await getProducts(merchantId: mId);
      final match = prods.where((p) => p.id == packUnit.productId);
      return match.isNotEmpty ? match.first : null;
    }

    return null;
  }

  @override
  Future<Product> saveProduct(
    Product product, {
    String? branchId,
    Quantity? initialStock,
    Money? initialCost,
  }) async {
    final pId = product.id.isEmpty ? _uuid.v4() : product.id;
    final now = DateTime.now();

    await _db.transaction(() async {
      final existing = await (_db.select(_db.products)..where((p) => p.id.equals(pId))).getSingleOrNull();
      if (existing != null &&
          (existing.baseUnitId != product.baseUnit.id ||
              existing.trackStock != product.trackStock ||
              existing.isActive != product.isActive)) {
        await StockQuantity.requireUnfrozen(
          _db, merchantId: existing.merchantId, productId: pId,
          productName: existing.name,
        );
      }
      if (existing != null && existing.baseUnitId != product.baseUnit.id) {
        final movement = await (_db.select(_db.stockMovements)..where((m) => m.productId.equals(pId))..limit(1)).getSingleOrNull();
        if (movement != null) throw StateError('Cannot change the base unit after stock movement');
      }
      if (initialStock != null && initialStock.isNegative) throw ArgumentError('Opening stock cannot be negative');
      if (initialStock != null && !initialStock.isZero && (!product.trackStock || branchId == null)) {
        throw StateError('Opening stock requires a tracked product and branch');
      }
      await _db.into(_db.products).insertOnConflictUpdate(
            ProductsCompanion.insert(
              id: pId,
              merchantId: product.merchantId,
              name: product.name,
              sku: Value(product.sku),
              barcode: Value(product.barcode),
              categoryId: Value(product.categoryId),
              baseUnitId: product.baseUnit.id,
              defaultSellingPrice: product.defaultSellingPrice.minorUnits,
              purchaseCost: product.purchaseCost.minorUnits,
              minSellingPrice: Value(product.minSellingPrice?.minorUnits),
              trackStock: Value(product.trackStock),
              isActive: Value(product.isActive),
              createdAt: Value(product.createdAt ?? now),
              updatedAt: Value(now),
            ),
          );

      // Save packaging units
      await (_db.delete(_db.productUnits)..where((t) => t.productId.equals(pId))).go();
      for (final pu in product.packagingUnits) {
        await _db.into(_db.productUnits).insert(
              ProductUnitsCompanion.insert(
                id: pu.id.isEmpty ? _uuid.v4() : pu.id,
                productId: pId,
                unitId: pu.unit.id,
                conversionFactor: pu.conversionFactor,
                barcode: Value(pu.barcode),
                sellingPrice: Value(pu.sellingPrice?.minorUnits),
                createdAt: Value(now),
              ),
            );
      }

      // If initial opening stock is supplied and branchId is given
      if (initialStock != null && !initialStock.isZero && branchId != null) {
        final cost = initialCost ?? product.purchaseCost;
        final stock = await StockQuantity.load(_db, merchantId: product.merchantId,
            branchId: branchId, productId: pId);
        final prior = await (_db.select(_db.stockMovements)..where((m) =>
            m.branchId.equals(branchId) & m.productId.equals(pId))..limit(1)).getSingleOrNull();
        if (stock.level != null || prior != null) throw StateError('Opening stock already exists');
        final quantity = stock.normalize(initialStock);
        final opening = stock.valueChange(
          quantity, valueDelta: StockValuation.valueAtUnitCost(quantity, cost.minorUnits),
        );

        await _db.into(_db.stockLevels).insertOnConflictUpdate(
              StockLevelsCompanion.insert(
                id: _uuid.v4(),
                merchantId: product.merchantId,
                branchId: branchId,
                productId: pId,
                currentQuantityValue: opening.quantityRaw,
                quantityScale: Value(quantity.scale),
                averageCost: Value(opening.averageCost(quantity.scale)!),
                lastCost: Value(cost.minorUnits),
                inventoryValue: Value(opening.inventoryValue),
                updatedAt: Value(now),
              ),
            );

        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: product.merchantId,
                branchId: branchId,
                productId: pId,
                movementType: 'opening',
                quantityValue: BigInt.from(quantity.rawValue),
                quantityScale: quantity.scale,
                costPrice: cost.minorUnits,
                inventoryValueDelta: Value(opening.valueDelta),
                referenceType: const Value('initial_stock'),
                notes: const Value('رصيد افتتاحي عند تعريف الصنف'),
                createdAt: Value(now),
              ),
            );
      }
    });

    final saved = await getProductById(pId);
    return saved ?? product.copyWith(id: pId);
  }

  @override
  Future<List<Category>> getCategories({String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId();
    if (mId == null) return [];

    final rows = await (_db.select(_db.categories)..where((t) => t.merchantId.equals(mId))).get();
    return rows
        .map((r) => Category(
              id: r.id,
              merchantId: r.merchantId,
              name: r.name,
              description: r.description,
            ))
        .toList();
  }

  @override
  Future<Category> createCategory(String name, {String? description, String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId() ?? 'default-merchant';
    final id = _uuid.v4();

    await _db.into(_db.categories).insert(
          CategoriesCompanion.insert(
            id: id,
            merchantId: mId,
            name: name,
            description: Value(description),
          ),
        );

    return Category(id: id, merchantId: mId, name: name, description: description);
  }

  @override
  Future<List<Unit>> getUnits({String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId();
    if (mId == null) return [];

    final rows = await (_db.select(_db.units)..where((t) => t.merchantId.equals(mId))).get();
    return rows
        .map((r) => Unit(
              id: r.id,
              merchantId: r.merchantId,
              name: r.name,
              symbol: r.symbol,
              scale: r.scale,
            ))
        .toList();
  }

  @override
  Future<Unit> createUnit(String name, String symbol, {int scale = 1, String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId() ?? 'default-merchant';
    final id = _uuid.v4();

    await _db.into(_db.units).insert(
          UnitsCompanion.insert(
            id: id,
            merchantId: mId,
            name: name,
            symbol: symbol,
            scale: Value(scale),
          ),
        );

    return Unit(id: id, merchantId: mId, name: name, symbol: symbol, scale: scale);
  }

  @override
  Future<void> seedDefaultsIfEmpty(BusinessPreset preset, {String? merchantId}) async {
    final mId = merchantId ?? await _getActiveMerchantId();
    if (mId == null) return;

    final existingUnits = await getUnits(merchantId: mId);
    if (existingUnits.isNotEmpty) return;

    final seedData = PresetCatalogSeeder.getSeedData(preset: preset, merchantId: mId);

    await _db.transaction(() async {
      for (final u in seedData.units) {
        await _db.into(_db.units).insert(
              UnitsCompanion.insert(
                id: u.id,
                merchantId: mId,
                name: u.name,
                symbol: u.symbol,
                scale: Value(u.scale),
              ),
            );
      }

      for (final c in seedData.categories) {
        await _db.into(_db.categories).insert(
              CategoriesCompanion.insert(
                id: c.id,
                merchantId: mId,
                name: c.name,
                description: Value(c.description),
              ),
            );
      }
    });
  }
}
