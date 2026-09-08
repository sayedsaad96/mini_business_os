import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Products and Inventory Drift Tables Integration Tests', () {
    test('can create and query categories', () async {
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: 'cat-1',
              merchantId: 'merch-1',
              name: 'خيوط وأسلاك خياطة',
              description: const Value('جميع أنواع الخيوط'),
            ),
          );

      final cats = await db.select(db.categories).get();
      expect(cats.length, equals(1));
      expect(cats.first.name, equals('خيوط وأسلاك خياطة'));
      expect(cats.first.description, equals('جميع أنواع الخيوط'));
    });

    test('can create units with integer and fractional scales', () async {
      // Discrete unit (piece) scale = 1
      await db.into(db.units).insert(
            UnitsCompanion.insert(
              id: 'unit-piece',
              merchantId: 'merch-1',
              name: 'قطعة',
              symbol: 'قطعة',
              scale: const Value(1),
            ),
          );

      // Fractional unit (meter) scale = 1000
      await db.into(db.units).insert(
            UnitsCompanion.insert(
              id: 'unit-meter',
              merchantId: 'merch-1',
              name: 'متر',
              symbol: 'م',
              scale: const Value(1000),
            ),
          );

      final units = await db.select(db.units).get();
      expect(units.length, equals(2));
      final meter = units.firstWhere((u) => u.id == 'unit-meter');
      expect(meter.scale, equals(1000));
      final piece = units.firstWhere((u) => u.id == 'unit-piece');
      expect(piece.scale, equals(1));
    });

    test('can insert product with base unit, packaging unit, and query linked records', () async {
      // Setup category and units
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(id: 'cat-thread', merchantId: 'merch-1', name: 'خيوط'),
          );
      await db.into(db.units).insert(
            UnitsCompanion.insert(id: 'unit-spool', merchantId: 'merch-1', name: 'بكرة', symbol: 'بكرة', scale: const Value(1)),
          );
      await db.into(db.units).insert(
            UnitsCompanion.insert(id: 'unit-box', merchantId: 'merch-1', name: 'علبة', symbol: 'علبة', scale: const Value(1)),
          );

      // Insert product: خيط تركي 40/2 (Default selling price: 15.00 EGP = 1500 minor units, cost: 10.00 EGP = 1000 minor units)
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              id: 'prod-1',
              merchantId: 'merch-1',
              name: 'خيط أسود تركي 40/2',
              barcode: const Value('6221234567890'),
              categoryId: const Value('cat-thread'),
              baseUnitId: 'unit-spool',
              defaultSellingPrice: 1500,
              purchaseCost: 1000,
              minSellingPrice: const Value(1200),
            ),
          );

      // Add packaging unit: 1 علبة = 12 بكرة (selling price override: 160.00 EGP = 16000 minor units)
      await db.into(db.productUnits).insert(
            ProductUnitsCompanion.insert(
              id: 'pu-1',
              productId: 'prod-1',
              unitId: 'unit-box',
              conversionFactor: 12,
              barcode: const Value('6221234567899'),
              sellingPrice: const Value(16000),
            ),
          );

      final products = await db.select(db.products).get();
      expect(products.length, equals(1));
      expect(products.first.name, equals('خيط أسود تركي 40/2'));
      expect(products.first.defaultSellingPrice, equals(1500));
      expect(products.first.purchaseCost, equals(1000));

      final packUnits = await (db.select(db.productUnits)..where((t) => t.productId.equals('prod-1'))).get();
      expect(packUnits.length, equals(1));
      expect(packUnits.first.conversionFactor, equals(12));
      expect(packUnits.first.sellingPrice, equals(16000));
    });

    test('can maintain stock levels and append immutable stock movements', () async {
      await db.into(db.merchants).insert(
            MerchantsCompanion.insert(id: 'merch-1', merchantCode: 'M01', businessName: 'محل البركة', businessPreset: 'garment_supplies'),
          );
      await db.into(db.branches).insert(
            BranchesCompanion.insert(id: 'branch-1', merchantId: 'merch-1', branchCode: 'B01', name: 'الفرع الرئيسي'),
          );
      await db.into(db.units).insert(
            UnitsCompanion.insert(id: 'unit-meter', merchantId: 'merch-1', name: 'متر', symbol: 'م', scale: const Value(1000)),
          );
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              id: 'prod-fabric',
              merchantId: 'merch-1',
              name: 'قماش بطانة ستان',
              baseUnitId: 'unit-meter',
              defaultSellingPrice: 7500,
              purchaseCost: 5000,
            ),
          );

      // Opening stock: 150.500 meters (rawValue = 150500, scale = 1000)
      await db.into(db.stockLevels).insert(
            StockLevelsCompanion.insert(
              id: 'sl-1',
              merchantId: 'merch-1',
              branchId: 'branch-1',
              productId: 'prod-fabric',
              currentQuantityValue: BigInt.from(150500),
              quantityScale: const Value(1000),
              averageCost: const Value(5000),
              lastCost: const Value(5000),
            ),
          );

      // Movement 1: Opening Stock Movement
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: 'sm-1',
              merchantId: 'merch-1',
              branchId: 'branch-1',
              productId: 'prod-fabric',
              movementType: 'opening',
              quantityValue: BigInt.from(150500),
              quantityScale: 1000,
              costPrice: 5000,
              referenceType: const Value('initial_stock'),
              notes: const Value('رصيد افتتاحي عند التأسيس'),
            ),
          );

      // Movement 2: Damage of 0.500 meters (rawValue = -500)
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: 'sm-2',
              merchantId: 'merch-1',
              branchId: 'branch-1',
              productId: 'prod-fabric',
              movementType: 'damage',
              quantityValue: BigInt.from(-500),
              quantityScale: 1000,
              costPrice: 5000,
              referenceType: const Value('damage_report'),
              notes: const Value('طرف التوب به عيب مصنعي وتلف'),
            ),
          );

      // Query stock level
      final stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-fabric'))).getSingle();
      expect(stock.currentQuantityValue, equals(BigInt.from(150500)));
      expect(stock.quantityScale, equals(1000));

      // Query movements ledger
      final movements = await (db.select(db.stockMovements)..where((m) => m.productId.equals('prod-fabric'))).get();
      expect(movements.length, equals(2));
      expect(movements[0].movementType, equals('opening'));
      expect(movements[1].movementType, equals('damage'));
      expect(movements[1].quantityValue, equals(BigInt.from(-500)));
      expect(movements[1].notes, contains('عيب مصنعي'));
    });
  });
}
