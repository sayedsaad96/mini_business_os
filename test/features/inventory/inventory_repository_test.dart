import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';

void main() {
  late AppDatabase db;
  late InventoryRepositoryImpl inventoryRepo;
  const merchantId = 'm-test';
  const branchId = 'b-test';
  const userId = 'u-admin';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    inventoryRepo = InventoryRepositoryImpl(db);

    // Setup base merchant, branch, user
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(id: merchantId, merchantCode: 'M01', businessName: 'محل البركة', businessPreset: 'garment_supplies'),
        );
    await db.into(db.branches).insert(
          BranchesCompanion.insert(id: branchId, merchantId: merchantId, branchCode: 'B01', name: 'الفرع الرئيسي'),
        );
    await db.into(db.users).insert(
          UsersCompanion.insert(id: userId, merchantId: merchantId, name: 'مالك النشاط', pinHash: 'hash', role: 'owner'),
        );

    // Setup unit and products
    await db.into(db.units).insert(
          UnitsCompanion.insert(id: 'u-piece', merchantId: merchantId, branchId: const Value(branchId), name: 'قطعة', symbol: 'قطعة', scale: const Value(1)),
        );
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-zipper',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'سحاب معدن 20 سم',
            baseUnitId: 'u-piece',
            defaultSellingPrice: 500, // 5.00 EGP
            purchaseCost: 300, // 3.00 EGP
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('InventoryRepositoryImpl Integration Tests', () {
    test('normalizes legacy levels and count to canonical unit scale', () async {
      await (db.update(db.units)..where((u) => u.id.equals('u-piece'))).write(const UnitsCompanion(scale: Value(1000)));
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'legacy', merchantId: merchantId, branchId: branchId,
        productId: 'prod-zipper', currentQuantityValue: BigInt.from(2),
        quantityScale: const Value(1),
      ));
      final beforeCount = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(beforeCount!.currentQuantity, const Quantity(2000, scale: 1000));
      final movement = await inventoryRepo.adjustStock(
        branchId: branchId, productId: 'prod-zipper',
        actualQuantity: const Quantity(1500, scale: 1000), reason: 'count', userId: userId,
      );
      expect(movement.quantity, const Quantity(500, scale: 1000));
      final level = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(level!.currentQuantity, const Quantity(1500, scale: 1000));
    });

    test('displays a legacy fractional piece without rounding it', () async {
      const recordedQuantity = Quantity(1500, scale: 1000);
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'legacy',
        merchantId: merchantId,
        branchId: branchId,
        productId: 'prod-zipper',
        currentQuantityValue: BigInt.from(recordedQuantity.rawValue),
        quantityScale: const Value(1000),
      ));

      final level = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      final levels = await inventoryRepo.getStockLevels(branchId);
      expect(level!.currentQuantity, recordedQuantity);
      expect(levels.single.currentQuantity, recordedQuantity);
    });

    test('damage cannot reduce stock below zero', () async {
      await expectLater(inventoryRepo.recordDamage(
        branchId: branchId, productId: 'prod-zipper',
        damagedQuantity: Quantity.integer(1), reason: 'damage', userId: userId,
      ), throwsA(anything));
      expect(await db.select(db.stockMovements).get(), isEmpty);
    });
    test('records opening stock and computes initial stock levels correctly', () async {
      final movement = StockMovement(
        id: 'sm-open',
        merchantId: merchantId,
        branchId: branchId,
        productId: 'prod-zipper',
        movementType: StockMovementType.opening,
        quantity: Quantity.integer(100),
        costPrice: const Money(300),
        notes: 'رصيد افتتاحي',
        createdAt: DateTime.now(),
        createdByUserId: userId,
      );

      await inventoryRepo.recordMovement(movement);

      final stockLevel = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(stockLevel, isNotNull);
      expect(stockLevel!.currentQuantity.rawValue, equals(100));
      expect(stockLevel.averageCost.minorUnits, equals(300));
      expect(stockLevel.lastCost.minorUnits, equals(300));

      final valuation = await inventoryRepo.getTotalInventoryValuation(branchId);
      // 100 * 300 = 30,000 minor units = 300.00 EGP
      expect(valuation.minorUnits, equals(30000));
    });

    test('updates stock level with Moving Weighted Average cost upon purchase', () async {
      // 1. Initial 100 units at 3.00 EGP (300 minor units)
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-1',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-zipper',
          movementType: StockMovementType.opening,
          quantity: Quantity.integer(100),
          costPrice: const Money(300),
          createdAt: DateTime.now(),
        ),
      );

      // 2. New Purchase: 100 units at 4.00 EGP (400 minor units)
      // New average cost = (100 * 300 + 100 * 400) / 200 = 70,000 / 200 = 350 minor units (3.50 EGP)
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-2',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-zipper',
          movementType: StockMovementType.purchase,
          quantity: Quantity.integer(100),
          costPrice: const Money(400),
          createdAt: DateTime.now(),
        ),
      );

      final stockLevel = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(stockLevel, isNotNull);
      expect(stockLevel!.currentQuantity.rawValue, equals(200));
      expect(stockLevel.averageCost.minorUnits, equals(350));
      expect(stockLevel.lastCost.minorUnits, equals(400));
    });

    test('adjustStock calculates delta, records movement, updates stock, and writes audit log', () async {
      // Start with 100
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-init',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-zipper',
          movementType: StockMovementType.opening,
          quantity: Quantity.integer(100),
          costPrice: const Money(300),
          createdAt: DateTime.now(),
        ),
      );

      // Physical count found 94 pieces (delta = -6)
      final adjMovement = await inventoryRepo.adjustStock(
        branchId: branchId,
        productId: 'prod-zipper',
        actualQuantity: Quantity.integer(94),
        reason: 'عجز أثناء الجرد السنوي',
        userId: userId,
      );

      expect(adjMovement.movementType, equals(StockMovementType.adjustmentOut));
      expect(adjMovement.quantity.rawValue, equals(6));
      expect(adjMovement.notes, contains('عجز أثناء الجرد'));

      // Check current stock is now 94
      final stockLevel = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(stockLevel!.currentQuantity.rawValue, equals(94));

      // Verify audit log exists
      final auditLogs = await db.select(db.auditLogs).get();
      expect(auditLogs.any((a) => a.action == 'STOCK_ADJUSTMENT' && (a.detailsJson ?? '').contains('94')), isTrue);
    });

    test('recordDamage decrements stock and writes audit log', () async {
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-init',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-zipper',
          movementType: StockMovementType.opening,
          quantity: Quantity.integer(50),
          costPrice: const Money(300),
          createdAt: DateTime.now(),
        ),
      );

      final damageMovement = await inventoryRepo.recordDamage(
        branchId: branchId,
        productId: 'prod-zipper',
        damagedQuantity: Quantity.integer(3),
        reason: 'سحابات مكسورة',
        userId: userId,
      );

      expect(damageMovement.movementType, equals(StockMovementType.damage));
      expect(damageMovement.quantity.rawValue, equals(3));

      final stockLevel = await inventoryRepo.getStockLevel(branchId, 'prod-zipper');
      expect(stockLevel!.currentQuantity.rawValue, equals(47));

      final auditLogs = await db.select(db.auditLogs).get();
      expect(auditLogs.any((a) => a.action == 'STOCK_DAMAGE' && (a.detailsJson ?? '').contains('مكسورة')), isTrue);
    });
  });
}
