import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/products/data/repositories/product_repository_impl.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_packaging_unit.dart';

void main() {
  late AppDatabase db;
  late ProductRepositoryImpl productRepo;
  const merchantId = 'm-test';
  const branchId = 'b-test';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    productRepo = ProductRepositoryImpl(db);

    // Setup base merchant and branch
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M01',
            businessName: 'محل البركة',
            businessPreset: 'garment_supplies',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branchId,
            merchantId: merchantId,
            branchCode: 'B01',
            name: 'الفرع الرئيسي',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ProductRepositoryImpl Integration Tests', () {
    test(
      'an existing product cannot be reassigned to another branch',
      () async {
        const otherBranch = 'other-branch';
        await db
            .into(db.branches)
            .insert(
              BranchesCompanion.insert(
                id: otherBranch,
                merchantId: merchantId,
                branchCode: 'B02',
                name: 'Other',
              ),
            );
        final unit = await productRepo.createUnit(
          'Piece',
          'pc',
          merchantId: merchantId,
          branchId: branchId,
        );
        final product = Product(
          id: 'branch-owned',
          merchantId: merchantId,
          name: 'Original',
          baseUnit: unit,
          defaultSellingPrice: const Money(100),
          purchaseCost: const Money(50),
        );
        await productRepo.saveProduct(product, branchId: branchId);

        await expectLater(
          productRepo.saveProduct(
            product.copyWith(name: 'Overwritten'),
            branchId: otherBranch,
          ),
          throwsStateError,
        );
        expect((await db.select(db.products).getSingle()).name, 'Original');
      },
    );

    test('each branch resolves its own base and packaging barcodes', () async {
      const otherBranch = 'other-branch';
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: otherBranch,
              merchantId: merchantId,
              branchCode: 'B02',
              name: 'Other',
            ),
          );
      final units = <String, String>{};
      final packUnits = <String, String>{};
      for (final scope in [otherBranch, branchId]) {
        final unit = await productRepo.createUnit(
          'Piece',
          'pc',
          merchantId: merchantId,
          branchId: scope,
        );
        final packUnit = await productRepo.createUnit(
          'Box',
          'box',
          merchantId: merchantId,
          branchId: scope,
        );
        units[scope] = unit.id;
        packUnits[scope] = packUnit.id;
        await productRepo.saveProduct(
          Product(
            id: 'product-$scope',
            merchantId: merchantId,
            name: 'Product $scope',
            barcode: 'equal-base-code',
            baseUnit: unit,
            defaultSellingPrice: const Money(100),
            purchaseCost: const Money(50),
            packagingUnits: [
              ProductPackagingUnit(
                id: 'package-$scope',
                productId: 'product-$scope',
                unit: packUnit,
                conversionFactor: 10,
                barcode: 'equal-package-code',
              ),
            ],
          ),
          branchId: scope,
        );
      }
      expect(await productRepo.getProducts(), isEmpty);
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'active-device',
              merchantId: merchantId,
              branchId: const Value(branchId),
              deviceName: 'Register',
              platform: 'windows',
            ),
          );
      for (final code in ['equal-base-code', 'equal-package-code']) {
        expect(
          (await productRepo.getProductByBarcode(code))?.id,
          'product-$branchId',
        );
        expect(
          (await productRepo.getProductByBarcode(
            code,
            branchId: otherBranch,
          ))?.id,
          'product-$otherBranch',
        );
      }
      expect(
        (await productRepo.getUnits()).map((u) => u.id).toSet(),
        {units[branchId]!, packUnits[branchId]!},
      );
      expect(await productRepo.getProductById('product-$otherBranch'), isNull);
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: 'legacy',
              merchantId: merchantId,
              name: 'Needs review',
              baseUnitId: units[branchId]!,
              defaultSellingPrice: 100,
              purchaseCost: 50,
            ),
          );
      expect(
        (await productRepo.getProducts(reviewOnly: true)).single.id,
        'legacy',
      );
      expect((await productRepo.getProducts()).single.id, 'product-$branchId');
      final legacy = (await productRepo.getProducts(reviewOnly: true)).single;
      await expectLater(productRepo.saveProduct(legacy), throwsStateError);
    });

    test(
      'opening stock uses canonical scale and cannot be applied twice',
      () async {
        await productRepo.seedDefaultsIfEmpty(
          BusinessPreset.garmentSupplies,
          merchantId: merchantId,
          branchId: branchId,
        );
        final meter = (await productRepo.getUnits(
          merchantId: merchantId,
          branchId: branchId,
        )).firstWhere((u) => u.scale == 1000);
        final product = Product(
          id: 'meter-product',
          merchantId: merchantId,
          name: 'Fabric',
          baseUnit: meter,
          defaultSellingPrice: const Money(100),
          purchaseCost: const Money(50),
        );
        await productRepo.saveProduct(
          product,
          branchId: branchId,
          initialStock: Quantity.integer(2),
        );
        final level = await db.select(db.stockLevels).getSingle();
        expect(level.currentQuantityValue, BigInt.from(2000));
        expect(level.quantityScale, 1000);
        await expectLater(
          productRepo.saveProduct(
            product,
            branchId: branchId,
            initialStock: Quantity.integer(1),
          ),
          throwsA(anything),
        );
        expect((await db.select(db.stockMovements).get()).length, 1);
      },
    );

    test('base unit cannot change after a posted movement', () async {
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.garmentSupplies,
        merchantId: merchantId,
        branchId: branchId,
      );
      final units = await productRepo.getUnits(
        merchantId: merchantId,
        branchId: branchId,
      );
      final product = Product(
        id: 'unit-product',
        merchantId: merchantId,
        name: 'Fabric',
        baseUnit: units.first,
        defaultSellingPrice: const Money(100),
        purchaseCost: const Money(50),
      );
      await productRepo.saveProduct(
        product,
        branchId: branchId,
        initialStock: Quantity.integer(1),
      );
      await expectLater(
        productRepo.saveProduct(
          product.copyWith(baseUnit: units[1]),
          branchId: branchId,
        ),
        throwsA(anything),
      );
    });
    test(
      'seedDefaultsIfEmpty seeds units and categories for garment supplies',
      () async {
        await productRepo.seedDefaultsIfEmpty(
          BusinessPreset.garmentSupplies,
          merchantId: merchantId,
          branchId: branchId,
        );

        final units = await productRepo.getUnits(
          merchantId: merchantId,
          branchId: branchId,
        );
        final categories = await productRepo.getCategories(
          merchantId: merchantId,
          branchId: branchId,
        );

        expect(units.length, greaterThanOrEqualTo(6));
        expect(units.any((u) => u.name == 'متر' && u.scale == 1000), isTrue);
        expect(units.any((u) => u.name == 'بكرة' && u.scale == 1), isTrue);

        expect(categories.length, greaterThanOrEqualTo(5));
        expect(categories.any((c) => c.name.contains('خيوط')), isTrue);

        // Calling again should not duplicate
        await productRepo.seedDefaultsIfEmpty(
          BusinessPreset.garmentSupplies,
          merchantId: merchantId,
          branchId: branchId,
        );
        final unitsAfter = await productRepo.getUnits(
          merchantId: merchantId,
          branchId: branchId,
        );
        expect(unitsAfter.length, equals(units.length));
      },
    );

    test('saveProduct creates product with packaging units and opening stock atomically', () async {
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.garmentSupplies,
        merchantId: merchantId,
        branchId: branchId,
      );
      final units = await productRepo.getUnits(
        merchantId: merchantId,
        branchId: branchId,
      );
      final spoolUnit = units.firstWhere((u) => u.name == 'بكرة');
      final boxUnit = units.firstWhere((u) => u.name == 'علبة');

      final product = Product(
        id: 'prod-thread-40',
        merchantId: merchantId,
        name: 'خيط أبيض 40/2 تركي',
        barcode: '622000000001',
        baseUnit: spoolUnit,
        defaultSellingPrice: const Money(1500), // 15.00 EGP
        purchaseCost: const Money(1000), // 10.00 EGP
        minSellingPrice: const Money(1200),
        packagingUnits: [
          ProductPackagingUnit(
            id: 'pu-1',
            productId: 'prod-thread-40',
            unit: boxUnit,
            conversionFactor: 12, // 1 box = 12 spools
            barcode: '622000000012',
            sellingPrice: const Money(16000), // 160.00 EGP
          ),
        ],
      );

      // Save product with opening stock of 100 spools at 10.00 EGP cost
      final savedProduct = await productRepo.saveProduct(
        product,
        branchId: branchId,
        initialStock: Quantity.integer(100),
        initialCost: const Money(1000),
      );

      expect(savedProduct.name, equals('خيط أبيض 40/2 تركي'));
      expect(savedProduct.packagingUnits.length, equals(1));

      // Query products by search
      final searchResults = await productRepo.getProducts(
        merchantId: merchantId,
        branchId: branchId,
        query: 'أبيض',
      );
      expect(searchResults.length, equals(1));
      expect(searchResults.first.id, equals('prod-thread-40'));

      // Query by barcode of base product
      final byBaseBarcode = await productRepo.getProductByBarcode(
        '622000000001',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(byBaseBarcode, isNotNull);
      expect(byBaseBarcode!.id, equals('prod-thread-40'));

      // Query by packaging unit barcode
      final byPackBarcode = await productRepo.getProductByBarcode(
        '622000000012',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(byPackBarcode, isNotNull);
      expect(byPackBarcode!.id, equals('prod-thread-40'));

      // Verify opening stock movement and level were atomically generated in DB
      final stockLevels = await (db.select(
        db.stockLevels,
      )..where((s) => s.productId.equals('prod-thread-40'))).get();
      expect(stockLevels.length, equals(1));
      expect(stockLevels.first.currentQuantityValue, equals(BigInt.from(100)));

      final movements = await (db.select(
        db.stockMovements,
      )..where((m) => m.productId.equals('prod-thread-40'))).get();
      expect(movements.length, equals(1));
      expect(movements.first.movementType, equals('opening'));
      expect(movements.first.quantityValue, equals(BigInt.from(100)));
    });

    test('manages categories with validation, deduplication, and safe unlink on delete', () async {
      final created = await productRepo.createCategory(
        '  سباكة  ',
        description: '  مواسير  ',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(created.name, 'سباكة');
      expect(created.description, 'مواسير');

      await expectLater(
        productRepo.createCategory('   ', merchantId: merchantId, branchId: branchId),
        throwsArgumentError,
      );
      await expectLater(
        productRepo.createCategory('سباكة', merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );

      await productRepo.createCategory(
        'كهرباء',
        merchantId: merchantId,
        branchId: branchId,
      );
      await expectLater(
        productRepo.updateCategory(
          created.id,
          name: 'كهرباء',
          merchantId: merchantId,
          branchId: branchId,
        ),
        throwsStateError,
      );

      final updated = await productRepo.updateCategory(
        created.id,
        name: '  سباكة وصحي  ',
        description: '   ',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(updated.name, 'سباكة وصحي');
      expect(updated.description, isNull);

      final unit = await productRepo.createUnit(
        'قطعة',
        'قطعة',
        merchantId: merchantId,
        branchId: branchId,
      );
      await productRepo.saveProduct(
        Product(
          id: 'p-plumbing',
          merchantId: merchantId,
          name: 'محبس مياه',
          categoryId: updated.id,
          baseUnit: unit,
          defaultSellingPrice: const Money(5000),
          purchaseCost: const Money(3000),
        ),
        branchId: branchId,
      );

      await productRepo.deleteCategory(
        updated.id,
        merchantId: merchantId,
        branchId: branchId,
      );
      final remainingCats = await productRepo.getCategories(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(remainingCats.any((c) => c.id == updated.id), isFalse);

      final productAfter = await productRepo.getProductById(
        'p-plumbing',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(productAfter, isNotNull);
      expect(productAfter!.categoryId, isNull);
    });

    test('protects units in use and prevents deleting the last remaining unit', () async {
      final piece = await productRepo.createUnit(
        '  قطعة  ',
        '  ق  ',
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(piece.name, 'قطعة');
      expect(piece.symbol, 'ق');

      // Cannot delete the only unit in branch
      await expectLater(
        productRepo.deleteUnit(piece.id, merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );

      // Duplicate name rejected
      await expectLater(
        productRepo.createUnit('قطعة', 'pc', merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );

      final unused = await productRepo.createUnit(
        'ماسورة',
        'مس',
        scale: 1,
        merchantId: merchantId,
        branchId: branchId,
      );
      // Unused unit scale can change freely
      final rescaled = await productRepo.updateUnit(
        unused.id,
        name: 'ماسورة',
        symbol: 'م',
        scale: 1000,
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(rescaled.scale, 1000);
      expect(rescaled.symbol, 'م');

      // Unused unit can be deleted
      await productRepo.deleteUnit(unused.id, merchantId: merchantId, branchId: branchId);
      expect(
        (await productRepo.getUnits(merchantId: merchantId, branchId: branchId)).length,
        1,
      );

      // Create packaging and sale-only units
      final packUnit = await productRepo.createUnit(
        'كرتونة',
        'ctn',
        merchantId: merchantId,
        branchId: branchId,
      );
      final saleOnlyUnit = await productRepo.createUnit(
        'ربطة',
        'bdl',
        merchantId: merchantId,
        branchId: branchId,
      );

      await productRepo.saveProduct(
        Product(
          id: 'p-pipe',
          merchantId: merchantId,
          name: 'كوع سباكة',
          baseUnit: piece,
          defaultSellingPrice: const Money(1500),
          purchaseCost: const Money(1000),
          packagingUnits: [
            ProductPackagingUnit(
              id: 'pu-pack',
              productId: 'p-pipe',
              unit: packUnit,
              conversionFactor: 10,
            ),
          ],
        ),
        branchId: branchId,
      );

      // Renaming in-use unit without changing scale succeeds
      final renamed = await productRepo.updateUnit(
        piece.id,
        name: 'حبة',
        symbol: 'حبة',
        scale: 1,
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(renamed.name, 'حبة');
      expect(renamed.symbol, 'حبة');

      // Changing scale on in-use unit is rejected
      await expectLater(
        productRepo.updateUnit(
          piece.id,
          name: 'حبة',
          symbol: 'حبة',
          scale: 1000,
          merchantId: merchantId,
          branchId: branchId,
        ),
        throwsStateError,
      );

      // Deleting base-unit-in-use or packaging-unit-in-use is rejected
      await expectLater(
        productRepo.deleteUnit(piece.id, merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );
      await expectLater(
        productRepo.deleteUnit(packUnit.id, merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );

      // Insert historical sale referencing saleOnlyUnit
      await db.into(db.customers).insert(
            CustomersCompanion.insert(
              id: 'cust-1',
              merchantId: merchantId,
              branchId: const Value(branchId),
              name: 'عميل نقدي',
            ),
          );
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-1',
              merchantId: merchantId,
              branchId: branchId,
              invoiceNumber: 'INV-001',
              customerId: 'cust-1',
              subtotal: 1500,
              totalAmount: 1500,
            ),
          );
      await db.into(db.saleItems).insert(
            SaleItemsCompanion.insert(
              id: 'si-1',
              saleId: 'sale-1',
              productId: 'p-pipe',
              productName: 'كوع سباكة',
              unitId: saleOnlyUnit.id,
              unitName: saleOnlyUnit.name,
              quantityValue: 1,
              quantityScale: 1,
              unitPrice: 1500,
              totalPrice: 1500,
            ),
          );

      await expectLater(
        productRepo.deleteUnit(saleOnlyUnit.id, merchantId: merchantId, branchId: branchId),
        throwsStateError,
      );
      await expectLater(
        productRepo.updateUnit(
          saleOnlyUnit.id,
          name: saleOnlyUnit.name,
          symbol: saleOnlyUnit.symbol,
          scale: 1000,
          merchantId: merchantId,
          branchId: branchId,
        ),
        throwsStateError,
      );
    });

    test('saves service without stock tracking, updates sku/isActive/multi-pack, and validates packaging units', () async {
      final piece = await productRepo.createUnit(
        'قطعة',
        'pc',
        merchantId: merchantId,
        branchId: branchId,
      );
      final box = await productRepo.createUnit(
        'علبة',
        'box',
        merchantId: merchantId,
        branchId: branchId,
      );
      final carton = await productRepo.createUnit(
        'كرتونة',
        'ctn',
        merchantId: merchantId,
        branchId: branchId,
      );

      // Save service with trackStock: false
      final service = await productRepo.saveProduct(
        Product(
          id: 'svc-install',
          merchantId: merchantId,
          name: 'خدمة تركيب سباكة',
          sku: 'SVC-001',
          baseUnit: piece,
          trackStock: false,
          defaultSellingPrice: const Money(15000),
          purchaseCost: const Money(0),
        ),
        branchId: branchId,
      );
      expect(service.trackStock, isFalse);
      expect(service.sku, 'SVC-001');
      expect(service.isActive, isTrue);

      // Save product with 2 packaging units
      final product = await productRepo.saveProduct(
        Product(
          id: 'prod-multi',
          merchantId: merchantId,
          name: 'محبس زاوية',
          sku: 'VLV-10',
          baseUnit: piece,
          defaultSellingPrice: const Money(4000),
          purchaseCost: const Money(2500),
          packagingUnits: [
            ProductPackagingUnit(
              id: 'pu-box',
              productId: 'prod-multi',
              unit: box,
              conversionFactor: 10,
              sellingPrice: const Money(38000),
            ),
            ProductPackagingUnit(
              id: 'pu-carton',
              productId: 'prod-multi',
              unit: carton,
              conversionFactor: 100,
              sellingPrice: const Money(350000),
            ),
          ],
        ),
        branchId: branchId,
      );
      expect(product.packagingUnits.length, 2);

      // Update sku, isActive, and packaging units
      final updated = await productRepo.saveProduct(
        product.copyWith(
          sku: 'VLV-10-PRO',
          isActive: false,
          packagingUnits: [
            ProductPackagingUnit(
              id: 'pu-box',
              productId: 'prod-multi',
              unit: box,
              conversionFactor: 12,
              sellingPrice: const Money(45000),
            ),
          ],
        ),
        branchId: branchId,
      );
      expect(updated.sku, 'VLV-10-PRO');
      expect(updated.isActive, isFalse);
      expect(updated.packagingUnits.length, 1);
      expect(updated.packagingUnits.single.conversionFactor, 12);

      // Reject packaging unit equal to base unit
      await expectLater(
        productRepo.saveProduct(
          product.copyWith(
            packagingUnits: [
              ProductPackagingUnit(
                id: 'pu-same',
                productId: 'prod-multi',
                unit: piece,
                conversionFactor: 2,
              ),
            ],
          ),
          branchId: branchId,
        ),
        throwsArgumentError,
      );

      // Reject duplicate packaging unit
      await expectLater(
        productRepo.saveProduct(
          product.copyWith(
            packagingUnits: [
              ProductPackagingUnit(
                id: 'pu-dup-1',
                productId: 'prod-multi',
                unit: box,
                conversionFactor: 10,
              ),
              ProductPackagingUnit(
                id: 'pu-dup-2',
                productId: 'prod-multi',
                unit: box,
                conversionFactor: 20,
              ),
            ],
          ),
          branchId: branchId,
        ),
        throwsArgumentError,
      );
    });
  });
}
