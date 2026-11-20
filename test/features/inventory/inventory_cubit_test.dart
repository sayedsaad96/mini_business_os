import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/inventory/presentation/cubit/inventory_cubit.dart';
import 'package:mini_business_os/features/inventory/presentation/cubit/inventory_state.dart';

void main() {
  late AppDatabase db;
  late InventoryRepositoryImpl inventoryRepo;
  late InventoryCubit cubit;
  const merchantId = 'm-test';
  const branchId = 'b-test';
  const userId = 'u-user';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    inventoryRepo = InventoryRepositoryImpl(db);
    cubit = InventoryCubit(inventoryRepo);

    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(id: merchantId, merchantCode: 'M01', businessName: 'محل البركة', businessPreset: 'garment_supplies'),
        );
    await db.into(db.branches).insert(
          BranchesCompanion.insert(id: branchId, merchantId: merchantId, branchCode: 'B01', name: 'الفرع الرئيسي'),
        );
    await db.into(db.users).insert(
          UsersCompanion.insert(id: userId, merchantId: merchantId, name: 'كاشير 1', pinHash: 'hash', role: 'cashier'),
        );
    await db.into(db.units).insert(
          UnitsCompanion.insert(id: 'u-piece', merchantId: merchantId, branchId: const Value(branchId), name: 'قطعة', symbol: 'قطعة', scale: const Value(1)),
        );
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-needle',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'إبر ماكينة سينجر',
            baseUnitId: 'u-piece',
            defaultSellingPrice: 200,
            purchaseCost: 120,
          ),
        );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('InventoryCubit Unit Tests', () {
    test('initial state is InventoryInitial', () {
      expect(cubit.state, isA<InventoryInitial>());
    });

    test('loadInventory loads stock levels and movements', () async {
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-1',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-needle',
          movementType: StockMovementType.opening,
          quantity: Quantity.integer(200),
          costPrice: const Money(120),
          createdAt: DateTime.now(),
        ),
      );

      await cubit.loadInventory(branchId);

      expect(cubit.state, isA<InventoryLoaded>());
      final loaded = cubit.state as InventoryLoaded;
      expect(loaded.stockLevels.length, equals(1));
      expect(loaded.stockLevels.first.currentQuantity.rawValue, equals(200));
      expect(loaded.totalValuation.minorUnits, equals(24000));
      expect(loaded.movements.length, equals(1));
    });

    test('adjustStock adjusts quantity and refreshes state', () async {
      await inventoryRepo.recordMovement(
        StockMovement(
          id: 'sm-1',
          merchantId: merchantId,
          branchId: branchId,
          productId: 'prod-needle',
          movementType: StockMovementType.opening,
          quantity: Quantity.integer(100),
          costPrice: const Money(120),
          createdAt: DateTime.now(),
        ),
      );

      await cubit.adjustStock(
        branchId: branchId,
        productId: 'prod-needle',
        actualQuantity: Quantity.integer(95),
        reason: 'عجز في العد',
        userId: userId,
      );

      expect(cubit.state, isA<InventoryLoaded>());
      final loaded = cubit.state as InventoryLoaded;
      expect(loaded.stockLevels.first.currentQuantity.rawValue, equals(95));
      expect(loaded.movements.length, equals(2));
    });
  });
}
