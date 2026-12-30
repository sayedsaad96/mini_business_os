import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/category.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_item_type.dart';
import '../../domain/models/product_packaging_unit.dart';
import '../../domain/models/unit.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/services/preset_catalog_seeder.dart';

class ProductRepositoryImpl implements ProductRepository, PagedProductRepository {
  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  ProductRepositoryImpl(this._db, {this._authorizer});

  Future<Branch?> _findBranch({String? merchantId, String? branchId}) async {
    if (branchId == null) {
      final device =
          await (_db.select(_db.devices)
                ..where((d) => d.isActive.equals(true))
                ..limit(1))
              .getSingleOrNull();
      if (device == null ||
          (merchantId != null && merchantId != device.merchantId)) {
        return null;
      }
      branchId = device.branchId;
      merchantId = device.merchantId;
    }
    if (branchId == null) return null;
    final query = _db.select(_db.branches)
      ..where((b) => b.id.equals(branchId!) & b.status.equals('active'));
    if (merchantId != null) {
      query.where((b) => b.merchantId.equals(merchantId!));
    }
    return query.getSingleOrNull();
  }

  Future<Branch> _requireBranch({String? merchantId, String? branchId}) async =>
      await _findBranch(merchantId: merchantId, branchId: branchId) ??
      (throw StateError(
        l10n(
          'يلزم اختيار فرع نشط لإدارة الأصناف',
          'An active branch must be selected to manage products',
        ),
      ));

  Expression<bool> _ownedProducts(Branch branch) =>
      _db.products.merchantId.equals(branch.merchantId) &
      _db.products.branchId.equals(branch.id);

  @override
  Future<ProductCatalogPage> getCatalogPage({
    required String merchantId,
    required String branchId,
    String? afterId,
    String? categoryId,
    String query = '',
    int limit = 50,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null || limit <= 0) return const ProductCatalogPage([], null);
    final products = _db.products;
    final validUnits = _db.selectOnly(_db.units)
      ..addColumns([_db.units.id])
      ..where(
        _db.units.merchantId.equals(branch.merchantId) &
            _db.units.branchId.equals(branch.id) &
            _db.units.scale.isBiggerThanValue(0),
      );
    final term = query.trim().toLowerCase();
    final results = <Product>[];
    var cursor = afterId;
    while (results.length < limit) {
      var filter =
          _ownedProducts(branch) &
          products.isSellable.equals(true) &
          products.baseUnitId.isInQuery(validUnits);
      if (cursor != null) {
        filter = filter & products.id.isBiggerThanValue(cursor);
      }
      if (categoryId != null) {
        filter = filter & products.categoryId.equals(categoryId);
      }
      final batch = _db.selectOnly(products)
        ..addColumns([
          products.id,
          products.name,
          products.barcode,
          products.sku,
        ])
        ..where(filter)
        ..orderBy([OrderingTerm.asc(products.id)])
        ..limit(100);
      final rows = await batch.get();
      if (rows.isEmpty) return ProductCatalogPage(results, null);
      final matches = <String>[];
      for (final row in rows) {
        cursor = row.read(products.id)!;
        final name = row.read(products.name)!;
        final barcode = row.read(products.barcode);
        final sku = row.read(products.sku);
        if (term.isEmpty ||
            name.toLowerCase().contains(term) ||
            (barcode?.toLowerCase().contains(term) ?? false) ||
            (sku?.toLowerCase().contains(term) ?? false)) {
          matches.add(cursor);
          if (matches.length == limit - results.length) break;
        }
      }
      if (matches.isNotEmpty) {
        final loaded = await _readProducts(
          branch,
          _ownedProducts(branch) & products.id.isIn(matches),
        );
        final byId = {for (final product in loaded) product.id: product};
        for (final id in matches) {
          final product = byId[id];
          if (product != null &&
              (categoryId == null || product.categoryId == categoryId)) {
            results.add(product);
          }
        }
      }
      if (results.length == limit) return ProductCatalogPage(results, cursor);
      if (cursor == rows.last.read(products.id) && rows.length < 100) {
        return ProductCatalogPage(results, null);
      }
    }
    return ProductCatalogPage(results, cursor);
    });
  }

  @override
  Future<ProductScanMatch?> findScanMatch(
    String code, {
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    final clean = code.trim();
    if (branch == null || clean.isEmpty) return null;
    final products = _db.products;
    final packages = _db.productUnits;
    final validUnits = _db.selectOnly(_db.units)
      ..addColumns([_db.units.id])
      ..where(
        _db.units.merchantId.equals(branch.merchantId) &
            _db.units.branchId.equals(branch.id) &
            _db.units.scale.isBiggerThanValue(0),
      );
    final active =
        _ownedProducts(branch) &
        products.isActive.equals(true) &
        products.isSellable.equals(true) &
        products.baseUnitId.isInQuery(validUnits);
    final baseRows =
        await (_db.select(products)
              ..where(
                (_) =>
                    active &
                    (products.barcode.equals(clean) |
                        products.sku.equals(clean)),
              )
              ..limit(2))
            .get();
    final packRows =
        await (_db.select(packages).join([
                innerJoin(
                  products,
                  products.id.equalsExp(packages.productId),
                  useColumns: false,
                ),
              ])
              ..where(
                active &
                    packages.barcode.equals(clean) &
                    packages.unitId.isInQuery(validUnits) &
                    packages.conversionFactor.isBiggerThanValue(0),
              )
              ..limit(2))
            .get();
    if (baseRows.length + packRows.length != 1) return null;
    final pack = packRows.isEmpty ? null : packRows.single.readTable(packages);
    final id = pack?.productId ?? baseRows.single.id;
    final product = (await _readProducts(
      branch,
      active & products.id.equals(id),
    )).singleOrNull;
    if (product == null) return null;
    final packaging = pack == null
        ? null
        : product.packagingUnits.where((p) => p.id == pack.id).singleOrNull;
    if (pack != null && packaging == null) return null;
    return ProductScanMatch(product, packaging);
    });
  }

  @override
  Future<List<Product>> getProducts({
    String? query,
    String? categoryId,
    String? merchantId,
    String? branchId,
    bool reviewOnly = false,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null) return [];
    final search = query?.trim() ?? '';
    var filter = reviewOnly
        ? _db.products.merchantId.equals(branch.merchantId) &
              _db.products.branchId.isNull()
        : _ownedProducts(branch);
    if (categoryId != null && categoryId.isNotEmpty) {
      filter = filter & _db.products.categoryId.equals(categoryId);
    }
    if (search.isNotEmpty) {
      filter =
          filter &
          (_db.products.name.like('%$search%') |
              _db.products.barcode.equals(search));
    }
    return _readProducts(branch, filter, reviewOnly: reviewOnly);
  }

  Future<List<Product>> _readProducts(
    Branch branch,
    Expression<bool> filter, {
    bool reviewOnly = false,
  }) => _db.transaction(() async {
    final products = _db.products;
    final units = _db.units;
    final categories = _db.categories;
    final packages = _db.productUnits;
    var unitScope = units.merchantId.equals(branch.merchantId);
    var categoryScope = categories.merchantId.equals(branch.merchantId);
    if (!reviewOnly) {
      unitScope = unitScope & units.branchId.equals(branch.id) &
          units.scale.isBiggerThanValue(0);
      categoryScope = categoryScope & categories.branchId.equals(branch.id);
    }

    // Hydrate each shared unit and category once instead of sending their
    // fields across the database isolate for every catalog product.
    final unitIds = _db.selectOnly(units)
      ..addColumns([units.id])
      ..where(unitScope);
    final rows = await (_db.select(products)..where((row) =>
      reviewOnly ? filter : filter & row.baseUnitId.isInQuery(unitIds))).get();
    if (rows.isEmpty) return [];

    final unitsById = {
      for (final unit in await (_db.select(units)..where((_) => unitScope)).get())
        unit.id: _mapUnit(unit),
    };
    final merchantRow = await (_db.select(_db.merchants)
          ..where((m) => m.id.equals(branch.merchantId)))
        .getSingleOrNull();
    final currency = Currency.fromCode(merchantRow?.currency);
    final categoriesById = {
      for (final category in await (_db.select(categories)
            ..where((_) => categoryScope)).get())
        category.id: category,
    };
    final packageScope = packages.unitId.isInQuery(unitIds) &
        (reviewOnly ? const Constant(true) : packages.conversionFactor.isBiggerThanValue(0));
    final packRows = await (_db.select(packages).join([
      innerJoin(products, products.id.equalsExp(packages.productId), useColumns: false),
    ])..where(filter & packageScope)).get();
    final packagingByProduct = <String, List<ProductPackagingUnit>>{};
    for (final row in packRows) {
      final pack = row.readTable(packages);
      (packagingByProduct[pack.productId] ??= []).add(
        ProductPackagingUnit(
          id: pack.id,
          productId: pack.productId,
          unit: unitsById[pack.unitId]!,
          conversionFactor: pack.conversionFactor,
          barcode: pack.barcode,
          sellingPrice: pack.sellingPrice == null
              ? null
              : Money(pack.sellingPrice!, currency: currency),
        ),
      );
    }

    return rows.map((product) {
      final category = categoriesById[product.categoryId];
      final baseUnit = unitsById[product.baseUnitId] ?? Unit(
        id: product.baseUnitId,
        merchantId: branch.merchantId,
        name: l10n('وحدة غير متاحة', 'Unavailable unit'),
        symbol: '',
      );
      return Product(
        id: product.id,
        merchantId: product.merchantId,
        branchId: product.branchId,
        name: product.name,
        sku: product.sku,
        barcode: product.barcode,
        categoryId: category?.id,
        categoryName: category?.name,
        baseUnit: baseUnit,
        packagingUnits: packagingByProduct[product.id] ?? const [],
        defaultSellingPrice: Money(
          product.defaultSellingPrice,
          currency: currency,
        ),
        purchaseCost: Money(product.purchaseCost, currency: currency),
        minSellingPrice: product.minSellingPrice == null
            ? null
            : Money(product.minSellingPrice!, currency: currency),
        trackStock: product.trackStock,
        isTaxable: product.isTaxable,
        isActive: product.isActive,
        itemType: ProductItemType.fromDb(product.itemType),
        isSellable: product.isSellable,
        reorderLevel: product.reorderLevelValue == null
            ? null
            : Quantity(
                product.reorderLevelValue!.toInt(),
                scale: baseUnit.scale,
              ),
        createdAt: product.createdAt,
        updatedAt: product.updatedAt,
      );
    }).toList();
  });

  @override
  Future<Product?> getProductById(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null) return null;
    return (await _readProducts(
      branch,
      _ownedProducts(branch) & _db.products.id.equals(id),
    )).singleOrNull;
  }

  @override
  Future<Product?> getProductByBarcode(
    String barcode, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    final code = barcode.trim();
    if (branch == null || code.isEmpty) return null;
    final products = _db.products;
    final packages = _db.productUnits;
    final units = _db.units;
    final active = _ownedProducts(branch) & products.isActive.equals(true);
    final base = await _readProducts(
      branch,
      active & products.barcode.equals(code),
    );

    final matches = await (_db.select(packages).join([
      innerJoin(products, products.id.equalsExp(packages.productId)),
      innerJoin(
        units,
        units.id.equalsExp(packages.unitId) &
            units.merchantId.equals(branch.merchantId) &
            units.branchId.equals(branch.id) &
            units.scale.isBiggerThanValue(0),
      ),
    ])
          ..where(active & packages.barcode.equals(code) & packages.conversionFactor.isBiggerThanValue(0))
          ..limit(2)).get();
    if (matches.isEmpty) return base.singleOrNull;
    if (base.isNotEmpty) return null;
    final id = matches.singleOrNull?.readTable(packages).productId;
    if (id == null) return null;
    return (await _readProducts(
      branch,
      active & products.id.equals(id),
    )).singleOrNull;
  }

  @override
  Future<Product> saveProduct(
    Product product, {
    String? branchId,
    Quantity? initialStock,
    Money? initialCost,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: product.merchantId,
      branchId: branchId ?? product.branchId,
    );
    final pId = product.id.isEmpty ? _uuid.v4() : product.id;
    final now = DateTime.now();

    if (branchId != null &&
        product.branchId != null &&
        product.branchId != branchId) {
      throw StateError(
        l10n(
          'الصنف يتبع فرعًا مختلفًا',
          'Product belongs to a different branch',
        ),
      );
    }
    if (product.packagingUnits.any((unit) => unit.conversionFactor <= 0)) {
      throw ArgumentError(
        l10n(
          'معامل تحويل العبوة يجب أن يكون أكبر من صفر',
          'Packaging conversion factor must be greater than zero',
        ),
      );
    }
    final seenPackUnits = <String>{};
    for (final unit in product.packagingUnits) {
      if (unit.unit.id == product.baseUnit.id) {
        throw ArgumentError(
          l10n(
            'وحدة التعبئة يجب أن تختلف عن وحدة القياس الأساسية',
            'Packaging unit must differ from the base unit',
          ),
        );
      }
      if (!seenPackUnits.add(unit.unit.id)) {
        throw ArgumentError(
          l10n(
            'لا يمكن تكرار نفس وحدة التعبئة لنفس الصنف',
            'Cannot duplicate the same packaging unit on one product',
          ),
        );
      }
    }
    return _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: product.merchantId,
        branchId: branchId,
      );
      final ownerBranch = branch.id;
      final existing = await (_db.select(
        _db.products,
      )..where((p) => p.id.equals(pId))).getSingleOrNull();
      if ((existing != null &&
              (existing.branchId != ownerBranch ||
                  existing.merchantId != branch.merchantId)) ||
          (product.branchId != null && product.branchId != ownerBranch)) {
        throw StateError(
          l10n(
            'الصنف خارج كتالوج هذا الفرع أو يحتاج مراجعة',
            'Product is outside this branch catalog or needs review',
          ),
        );
      }
      for (final unitId in {
        product.baseUnit.id,
        ...product.packagingUnits.map((item) => item.unit.id),
      }) {
        await StockQuantity.requireUnit(
          _db,
          merchantId: branch.merchantId,
          branchId: ownerBranch,
          unitId: unitId,
        );
      }
      final categoryId = product.categoryId;
      if (categoryId != null &&
          await (_db.select(_db.categories)..where(
                    (c) =>
                        c.id.equals(categoryId) &
                        c.merchantId.equals(branch.merchantId) &
                        c.branchId.equals(ownerBranch),
                  ))
                  .getSingleOrNull() ==
              null) {
        throw StateError(
          l10n(
            'التصنيف خارج كتالوج هذا الفرع',
            'Category is outside this branch catalog',
          ),
        );
      }
      if (existing != null &&
          (existing.baseUnitId != product.baseUnit.id ||
              existing.trackStock != product.trackStock ||
              existing.isActive != product.isActive)) {
        await StockQuantity.requireUnfrozen(
          _db,
          merchantId: existing.merchantId,
          productId: pId,
          branchId: ownerBranch,
          productName: existing.name,
        );
      }
      if (existing != null &&
          (existing.baseUnitId != product.baseUnit.id ||
              existing.trackStock != product.trackStock) &&
          await (_db.select(_db.commercialRecords)..where((r) =>
              r.merchantId.equals(existing.merchantId) &
              r.branchId.equals(ownerBranch) &
              r.kind.equals('fabric_profiles') &
              r.id.equals(pId))).getSingleOrNull() != null) {
        throw StateError(l10n(
          'لا يمكن تغيير وحدة أو تتبع مخزون صنف له لفات',
          'Cannot change the base unit or stock tracking for fabric rolls',
        ));
      }
      if (existing != null && existing.baseUnitId != product.baseUnit.id) {
        final movement =
            await (_db.select(_db.stockMovements)
                  ..where((m) => m.productId.equals(pId))
                  ..limit(1))
                .getSingleOrNull();
        if (movement != null) {
          throw StateError(
            l10n(
              'لا يمكن تغيير الوحدة الأساسية بعد وجود حركة مخزون',
              'Cannot change the base unit after stock movement',
            ),
          );
        }
      }
      if (initialStock != null && initialStock.isNegative) {
        throw ArgumentError(
          l10n(
            'الرصيد الافتتاحي لا يمكن أن يكون سالباً',
            'Opening stock cannot be negative',
          ),
        );
      }
      if (initialStock != null && !initialStock.isZero && !product.trackStock) {
        throw StateError(
          l10n(
            'الرصيد الافتتاحي يتطلب صنفاً خاضعاً لتتبع المخزون وفرعاً',
            'Opening stock requires a tracked product and branch',
          ),
        );
      }
      await _db
          .into(_db.products)
          .insertOnConflictUpdate(
            ProductsCompanion.insert(
              id: pId,
              merchantId: product.merchantId,
              branchId: Value(ownerBranch),
              name: product.name,
              sku: Value(product.sku),
              barcode: Value(product.barcode),
              categoryId: Value(product.categoryId),
              baseUnitId: product.baseUnit.id,
              defaultSellingPrice: product.defaultSellingPrice.minorUnits,
              purchaseCost: product.purchaseCost.minorUnits,
              minSellingPrice: Value(product.minSellingPrice?.minorUnits),
              trackStock: Value(product.trackStock),
              isTaxable: Value(product.isTaxable),
              isActive: Value(product.isActive),
              itemType: Value(product.itemType.dbValue),
              isSellable: Value(product.isSellable),
              reorderLevelValue: Value(
                product.reorderLevel == null
                    ? null
                    : BigInt.from(product.reorderLevel!.rawValue),
              ),
              createdAt: Value(existing?.createdAt ?? product.createdAt ?? now),
              updatedAt: Value(now),
            ),
          );

      // Save packaging units
      await (_db.delete(
        _db.productUnits,
      )..where((t) => t.productId.equals(pId))).go();
      for (final pu in product.packagingUnits) {
        await _db
            .into(_db.productUnits)
            .insert(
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

      if (initialStock != null && !initialStock.isZero) {
        final cost = initialCost ?? product.purchaseCost;
        final stock = await StockQuantity.load(
          _db,
          merchantId: product.merchantId,
          branchId: ownerBranch,
          productId: pId,
        );
        final prior =
            await (_db.select(_db.stockMovements)
                  ..where(
                    (m) =>
                        m.branchId.equals(ownerBranch) &
                        m.productId.equals(pId),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (stock.level != null || prior != null) {
          throw StateError(
            l10n(
              'الرصيد الافتتاحي مسجّل بالفعل',
              'Opening stock already exists',
            ),
          );
        }
        final quantity = stock.normalize(initialStock);
        final opening = stock.valueChange(
          quantity,
          valueDelta: StockValuation.valueAtUnitCost(quantity, cost.minorUnits),
        );

        await _db
            .into(_db.stockLevels)
            .insertOnConflictUpdate(
              StockLevelsCompanion.insert(
                id: _uuid.v4(),
                merchantId: product.merchantId,
                branchId: ownerBranch,
                productId: pId,
                currentQuantityValue: opening.quantityRaw,
                quantityScale: Value(quantity.scale),
                averageCost: Value(opening.averageCost(quantity.scale)!),
                lastCost: Value(cost.minorUnits),
                inventoryValue: Value(opening.inventoryValue),
                updatedAt: Value(now),
              ),
            );

        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: product.merchantId,
                branchId: ownerBranch,
                productId: pId,
                movementType: 'opening',
                quantityValue: BigInt.from(quantity.rawValue),
                quantityScale: quantity.scale,
                costPrice: cost.minorUnits,
                inventoryValueDelta: Value(opening.valueDelta),
                referenceType: const Value('initial_stock'),
                notes: Value(
                  l10n(
                    'رصيد افتتاحي عند تعريف الصنف',
                    'Opening stock on product creation',
                  ),
                ),
                createdAt: Value(now),
              ),
            );
      }
      return (await _readProducts(
        branch,
        _ownedProducts(branch) & _db.products.id.equals(pId),
      )).single;
    });
  }

  @override
  Future<List<Category>> getCategories({
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null) return [];
    return (await _categories(branch))
        .map(
          (row) => Category(
            id: row.id,
            merchantId: row.merchantId,
            branchId: row.branchId,
            name: row.name,
            description: row.description,
          ),
        )
        .toList();
  }

  @override
  Future<Category> createCategory(
    String name, {
    String? description,
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError(
        l10n('اسم التصنيف مطلوب', 'Category name is required'),
      );
    }
    final cleanDesc = _cleanOptional(description);
    return _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      if (await _hasDuplicateCategoryName(branch, trimmedName)) {
        throw StateError(
          l10n(
            'يوجد تصنيف آخر بنفس الاسم في هذا الفرع',
            'A category with this name already exists in this branch',
          ),
        );
      }
      final id = _uuid.v4();
      await _db
          .into(_db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: id,
              merchantId: branch.merchantId,
              branchId: Value(branch.id),
              name: trimmedName,
              description: Value(cleanDesc),
            ),
          );
      return Category(
        id: id,
        merchantId: branch.merchantId,
        branchId: branch.id,
        name: trimmedName,
        description: cleanDesc,
      );
    });
  }

  @override
  Future<Category> updateCategory(
    String id, {
    required String name,
    String? description,
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError(
        l10n('اسم التصنيف مطلوب', 'Category name is required'),
      );
    }
    final cleanDesc = _cleanOptional(description);
    return _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      final existing =
          await (_db.select(_db.categories)..where(
                (c) =>
                    c.id.equals(id) &
                    c.merchantId.equals(branch.merchantId) &
                    c.branchId.equals(branch.id),
              ))
              .getSingleOrNull();
      if (existing == null) {
        throw StateError(
          l10n(
            'التصنيف غير موجود في هذا الفرع',
            'Category does not exist in this branch',
          ),
        );
      }
      if (await _hasDuplicateCategoryName(
        branch,
        trimmedName,
        excludeId: id,
      )) {
        throw StateError(
          l10n(
            'يوجد تصنيف آخر بنفس الاسم في هذا الفرع',
            'A category with this name already exists in this branch',
          ),
        );
      }
      await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(trimmedName),
          description: Value(cleanDesc),
        ),
      );
      return Category(
        id: id,
        merchantId: branch.merchantId,
        branchId: branch.id,
        name: trimmedName,
        description: cleanDesc,
      );
    });
  }

  @override
  Future<void> deleteCategory(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      final existing =
          await (_db.select(_db.categories)..where(
                (c) =>
                    c.id.equals(id) &
                    c.merchantId.equals(branch.merchantId) &
                    c.branchId.equals(branch.id),
              ))
              .getSingleOrNull();
      if (existing == null) {
        throw StateError(
          l10n(
            'التصنيف غير موجود في هذا الفرع',
            'Category does not exist in this branch',
          ),
        );
      }
      await (_db.update(_db.products)..where(
            (p) =>
                p.merchantId.equals(branch.merchantId) &
                p.branchId.equals(branch.id) &
                p.categoryId.equals(id),
          ))
          .write(const ProductsCompanion(categoryId: Value(null)));
      await (_db.delete(_db.categories)..where((c) => c.id.equals(id))).go();
    });
  }

  @override
  Future<List<Unit>> getUnits({String? merchantId, String? branchId}) async {
    await _authorizer?.requireCapability(
      AppCapability.viewProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null) return [];
    return (await _units(branch)).map(_mapUnit).toList();
  }

  @override
  Future<Unit> createUnit(
    String name,
    String symbol, {
    int scale = 1,
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final trimmedName = name.trim();
    final trimmedSymbol = symbol.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError(
        l10n('اسم وحدة القياس مطلوب', 'Unit name is required'),
      );
    }
    if (trimmedSymbol.isEmpty) {
      throw ArgumentError(
        l10n('رمز وحدة القياس مطلوب', 'Unit symbol is required'),
      );
    }
    if (scale <= 0) throw ArgumentError.value(scale, 'scale');
    return _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      if (await _hasDuplicateUnitName(branch, trimmedName)) {
        throw StateError(
          l10n(
            'توجد وحدة قياس أخرى بنفس الاسم في هذا الفرع',
            'A unit with this name already exists in this branch',
          ),
        );
      }
      final id = _uuid.v4();
      await _db
          .into(_db.units)
          .insert(
            UnitsCompanion.insert(
              id: id,
              merchantId: branch.merchantId,
              branchId: Value(branch.id),
              name: trimmedName,
              symbol: trimmedSymbol,
              scale: Value(scale),
            ),
          );
      return Unit(
        id: id,
        merchantId: branch.merchantId,
        branchId: branch.id,
        name: trimmedName,
        symbol: trimmedSymbol,
        scale: scale,
      );
    });
  }

  @override
  Future<Unit> updateUnit(
    String id, {
    required String name,
    required String symbol,
    int? scale,
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    final trimmedName = name.trim();
    final trimmedSymbol = symbol.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError(
        l10n('اسم وحدة القياس مطلوب', 'Unit name is required'),
      );
    }
    if (trimmedSymbol.isEmpty) {
      throw ArgumentError(
        l10n('رمز وحدة القياس مطلوب', 'Unit symbol is required'),
      );
    }
    if (scale != null && scale <= 0) {
      throw ArgumentError.value(scale, 'scale');
    }
    return _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      final existing =
          await (_db.select(_db.units)..where(
                (u) =>
                    u.id.equals(id) &
                    u.merchantId.equals(branch.merchantId) &
                    u.branchId.equals(branch.id),
              ))
              .getSingleOrNull();
      if (existing == null) {
        throw StateError(
          l10n(
            'وحدة القياس غير موجودة في هذا الفرع',
            'Unit does not exist in this branch',
          ),
        );
      }
      if (await _hasDuplicateUnitName(branch, trimmedName, excludeId: id)) {
        throw StateError(
          l10n(
            'توجد وحدة قياس أخرى بنفس الاسم في هذا الفرع',
            'A unit with this name already exists in this branch',
          ),
        );
      }
      final nextScale = scale ?? existing.scale;
      if (nextScale != existing.scale && await _isUnitInUse(id)) {
        throw StateError(
          l10n(
            'لا يمكن تغيير مقياس وحدة مستخدمة في أصناف أو فواتير',
            'Cannot change the scale of a unit used by products or invoices',
          ),
        );
      }
      await (_db.update(_db.units)..where((u) => u.id.equals(id))).write(
        UnitsCompanion(
          name: Value(trimmedName),
          symbol: Value(trimmedSymbol),
          scale: Value(nextScale),
        ),
      );
      return Unit(
        id: id,
        merchantId: branch.merchantId,
        branchId: branch.id,
        name: trimmedName,
        symbol: trimmedSymbol,
        scale: nextScale,
      );
    });
  }

  @override
  Future<void> deleteUnit(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _db.transaction(() async {
      final branch = await _requireBranch(
        merchantId: merchantId,
        branchId: branchId,
      );
      final units = await _units(branch);
      final existing = units.where((u) => u.id == id).singleOrNull;
      if (existing == null) {
        throw StateError(
          l10n(
            'وحدة القياس غير موجودة في هذا الفرع',
            'Unit does not exist in this branch',
          ),
        );
      }
      if (units.length <= 1) {
        throw StateError(
          l10n(
            'يجب الإبقاء على وحدة قياس واحدة على الأقل للفرع',
            'At least one unit of measure must remain for the branch',
          ),
        );
      }
      if (await _isUnitInUse(id)) {
        throw StateError(
          l10n(
            'لا يمكن حذف وحدة مستخدمة في أصناف أو فواتير',
            'Cannot delete a unit used by products or invoices',
          ),
        );
      }
      await (_db.delete(_db.units)..where((u) => u.id.equals(id))).go();
    });
  }

  String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<bool> _hasDuplicateCategoryName(
    Branch branch,
    String name, {
    String? excludeId,
  }) async {
    final normalized = name.toLowerCase();
    final rows = await _categories(branch);
    return rows.any(
      (c) => c.id != excludeId && c.name.trim().toLowerCase() == normalized,
    );
  }

  Future<bool> _hasDuplicateUnitName(
    Branch branch,
    String name, {
    String? excludeId,
  }) async {
    final normalized = name.toLowerCase();
    final rows = await _units(branch);
    return rows.any(
      (u) => u.id != excludeId && u.name.trim().toLowerCase() == normalized,
    );
  }

  Future<bool> _isUnitInUse(String unitId) async {
    final productMatch =
        await (_db.select(_db.products)
              ..where((p) => p.baseUnitId.equals(unitId))
              ..limit(1))
            .getSingleOrNull();
    if (productMatch != null) return true;
    final packMatch =
        await (_db.select(_db.productUnits)
              ..where((p) => p.unitId.equals(unitId))
              ..limit(1))
            .getSingleOrNull();
    if (packMatch != null) return true;
    final saleMatch =
        await (_db.select(_db.saleItems)
              ..where((s) => s.unitId.equals(unitId))
              ..limit(1))
            .getSingleOrNull();
    if (saleMatch != null) return true;
    final purchaseMatch =
        await (_db.select(_db.purchaseItems)
              ..where((p) => p.unitId.equals(unitId))
              ..limit(1))
            .getSingleOrNull();
    if (purchaseMatch != null) return true;
    final returnMatch =
        await (_db.select(_db.returnItems)
              ..where((r) => r.unitId.equals(unitId))
              ..limit(1))
            .getSingleOrNull();
    return returnMatch != null;
  }

  @override
  Future<void> seedDefaultsIfEmpty(
    BusinessPreset preset, {
    String? merchantId,
    String? branchId,
  }) async {
    final branch = await _findBranch(
      merchantId: merchantId,
      branchId: branchId,
    );
    if (branch == null) return;
    await _db.transaction(() async {
      final seed = PresetCatalogSeeder.getSeedData(
        preset: preset,
        merchantId: branch.merchantId,
      );
      if ((await _units(branch)).isEmpty) {
        await _db.batch(
          (batch) => batch.insertAll(
            _db.units,
            seed.units.map(
              (unit) => UnitsCompanion.insert(
                id: unit.id,
                merchantId: branch.merchantId,
                branchId: Value(branch.id),
                name: unit.name,
                symbol: unit.symbol,
                scale: Value(unit.scale),
              ),
            ),
          ),
        );
      }
      if ((await _categories(branch)).isEmpty) {
        await _db.batch(
          (batch) => batch.insertAll(
            _db.categories,
            seed.categories.map(
              (category) => CategoriesCompanion.insert(
                id: category.id,
                merchantId: branch.merchantId,
                branchId: Value(branch.id),
                name: category.name,
                description: Value(category.description),
              ),
            ),
          ),
        );
      }
    });
  }

  Future<List<CategoryEntry>> _categories(Branch branch) =>
      (_db.select(_db.categories)..where(
            (c) =>
                c.merchantId.equals(branch.merchantId) &
                c.branchId.equals(branch.id),
          ))
          .get();

  Future<List<UnitEntry>> _units(Branch branch) =>
      (_db.select(_db.units)..where(
            (u) =>
                u.merchantId.equals(branch.merchantId) &
                u.branchId.equals(branch.id),
          ))
          .get();

  Unit _mapUnit(UnitEntry row) => Unit(
    id: row.id,
    merchantId: row.merchantId,
    branchId: row.branchId,
    name: row.name,
    symbol: row.symbol,
    scale: row.scale,
  );
}
