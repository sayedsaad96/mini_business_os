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
      for (final scope in [otherBranch, branchId]) {
        final unit = await productRepo.createUnit(
          'Piece',
          'pc',
          merchantId: merchantId,
          branchId: scope,
        );
        units[scope] = unit.id;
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
                unit: unit,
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
      expect((await productRepo.getUnits()).single.id, units[branchId]);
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
  });
}
