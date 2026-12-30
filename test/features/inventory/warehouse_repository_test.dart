import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/production_repository.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/warehouse_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/settings/domain/repositories/settings_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<({String merchantId, String branchId})> bootMerchant({
    BusinessPreset preset = BusinessPreset.generalTrade,
  }) async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: ActivationPayload.demoCodeFor(preset),
      deviceName: 'Factory Desk',
      ownerPin: '7416',
      customPreset: preset,
    );
    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    return (merchantId: merchant.id, branchId: branch.id);
  }

  test(
    'seeds default warehouses idempotently for general and manufacturing modes',
    () async {
      final ctx = await bootMerchant();
      final whRepo = getIt<WarehouseRepository>();

      await whRepo.seedDefaultWarehousesIfEmpty(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        forManufacturing: true,
      );
      await whRepo.seedDefaultWarehousesIfEmpty(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        forManufacturing: false,
      );

      final warehouses = await whRepo.getWarehouses(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      expect(warehouses.length, 3);
      expect(
        warehouses.map((w) => w.warehouseType).toSet(),
        containsAll([
          WarehouseType.rawMaterials,
          WarehouseType.finishedGoods,
          WarehouseType.scrap,
        ]),
      );
      expect(warehouses.where((w) => w.isDefault).length, 1);
    },
  );

  test(
    'creates, edits, prevents duplicate names, and protects last active warehouse',
    () async {
      final ctx = await bootMerchant();
      final whRepo = getIt<WarehouseRepository>();

      final main = await whRepo.saveWarehouse(
        Warehouse(
          id: 'wh-main',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'المخزن الرئيسي',
          warehouseType: WarehouseType.general,
          isDefault: true,
        ),
      );
      expect(main.isDefault, isTrue);

      await expectLater(
        () => whRepo.saveWarehouse(
          Warehouse(
            id: 'wh-dup',
            merchantId: ctx.merchantId,
            branchId: ctx.branchId,
            name: ' المخزن الرئيسي ',
          ),
        ),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        () => whRepo.saveWarehouse(main.copyWith(isActive: false)),
        throwsA(isA<StateError>()),
      );

      final raw = await whRepo.saveWarehouse(
        Warehouse(
          id: 'wh-raw',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'مخزن الخامات',
          warehouseType: WarehouseType.rawMaterials,
          isDefault: true,
        ),
      );
      expect(raw.isDefault, isTrue);

      final all = await whRepo.getWarehouses(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      expect(all.where((w) => w.isDefault).single.id, 'wh-raw');
      await whRepo.saveWarehouse(raw.copyWith(isActive: false));
      final remaining = await whRepo.getWarehouses(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      expect(remaining.single.isDefault, isTrue);
    },
  );

  test(
    'transfers fractional quantities between warehouses and enforces stock balance',
    () async {
      final ctx = await bootMerchant(preset: BusinessPreset.factoryOperations);
      final whRepo = getIt<WarehouseRepository>();
      final productRepo = getIt<ProductRepository>();

      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.factoryOperations,
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      final units = await productRepo.getUnits(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      final kg = units.firstWhere((u) => u.scale == 1000);

      final resin = await productRepo.saveProduct(
        Product(
          id: 'prod-resin',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'حبيبات بلاستيك خام',
          baseUnit: kg,
          defaultSellingPrice: const Money(5000),
          purchaseCost: const Money(3000),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: ctx.branchId,
      );

      final rawWh = await whRepo.saveWarehouse(
        Warehouse(
          id: 'wh-raw',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'مخزن الخامات',
          warehouseType: WarehouseType.rawMaterials,
          isDefault: true,
        ),
      );
      final wipWh = await whRepo.saveWarehouse(
        Warehouse(
          id: 'wh-wip',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'صالة التشغيل',
          warehouseType: WarehouseType.wip,
        ),
      );

      await expectLater(
        () => whRepo.adjustWarehouseStock(
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          warehouseId: rawWh.id,
          productId: resin.id,
          delta: const Quantity(10),
        ),
        throwsArgumentError,
      );
      await whRepo.adjustWarehouseStock(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        warehouseId: rawWh.id,
        productId: resin.id,
        delta: const Quantity(10500, scale: 1000),
      );

      await expectLater(
        () => whRepo.transferBetweenWarehouses(
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          fromWarehouseId: rawWh.id,
          toWarehouseId: wipWh.id,
          productId: resin.id,
          quantity: const Quantity(12000, scale: 1000),
        ),
        throwsA(isA<StateError>()),
      );

      final transfer = await whRepo.transferBetweenWarehouses(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        fromWarehouseId: rawWh.id,
        toWarehouseId: wipWh.id,
        productId: resin.id,
        quantity: const Quantity(2750, scale: 1000),
        notes: 'صرف للتشغيلة الأولى',
      );
      expect(transfer.transferNumber, 'WTR-0001');

      final rawStock = (await whRepo.getWarehouseStock(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        warehouseId: rawWh.id,
      )).single;
      final wipStock = (await whRepo.getWarehouseStock(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        warehouseId: wipWh.id,
      )).single;
      expect(rawStock.currentQuantity, const Quantity(7750, scale: 1000));
      expect(wipStock.currentQuantity, const Quantity(2750, scale: 1000));

      final transfers = await whRepo.getWarehouseTransfers(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      expect(transfers.length, 1);
      expect(transfers.single.notes, 'صرف للتشغيلة الأولى');
    },
  );

  test(
    'factory manufacturing stays enabled while warehouse tracking remains optional',
    () async {
      final ctx = await bootMerchant(preset: BusinessPreset.factoryOperations);
      final repo = getIt<SettingsRepository>();
      final current = await repo.getSettings(ctx.merchantId, branchId: ctx.branchId);
      final saved = await repo.saveSettings(
        current.copyWith(manufacturingEnabled: false, multiWarehouseEnabled: false),
        branchId: ctx.branchId,
      );
      expect(saved.manufacturingEnabled, isTrue);
      expect(saved.multiWarehouseEnabled, isFalse);
    },
  );

  test(
    'optional manufacturingEnabled toggle unlocks production orders on general_trade merchant',
    () async {
      final ctx = await bootMerchant(preset: BusinessPreset.generalTrade);
      final settingsRepo = getIt<SettingsRepository>();
      final productRepo = getIt<ProductRepository>();
      final prodRepo = getIt<ProductionRepository>();

      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.generalTrade,
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      );
      final piece = (await productRepo.getUnits(
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
      )).firstWhere((u) => u.scale == 1);

      final raw = await productRepo.saveProduct(
        Product(
          id: 'p-raw',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'قماش خام',
          baseUnit: piece,
          defaultSellingPrice: const Money(1000),
          purchaseCost: const Money(500),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: ctx.branchId,
        initialStock: const Quantity(10, scale: 1),
        initialCost: const Money(500),
      );
      final finished = await productRepo.saveProduct(
        Product(
          id: 'p-fin',
          merchantId: ctx.merchantId,
          branchId: ctx.branchId,
          name: 'منتج نهائي',
          baseUnit: piece,
          defaultSellingPrice: const Money(2500),
          purchaseCost: const Money(0),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: ctx.branchId,
      );

      final order = ProductionOrder(
        id: 'po-opt-in-1',
        merchantId: ctx.merchantId,
        branchId: ctx.branchId,
        outputProductId: finished.id,
        outputQuantity: const Quantity(2, scale: 1),
        materials: {raw.id: const Quantity(4, scale: 1)},
      );

      // Blocked when disabled by default on general_trade
      await expectLater(
        () => prodRepo.preview(order),
        throwsA(isA<StateError>()),
      );

      // Enable manufacturing optionally in settings
      final current = await settingsRepo.getSettings(
        ctx.merchantId,
        branchId: ctx.branchId,
      );
      final updated = await settingsRepo.saveSettings(
        current.copyWith(
          manufacturingEnabled: true,
          multiWarehouseEnabled: true,
        ),
        branchId: ctx.branchId,
      );
      expect(updated.manufacturingEnabled, isTrue);
      expect(updated.multiWarehouseEnabled, isTrue);

      final quote = await prodRepo.preview(order);
      expect(quote.totalCost, const Money(2000));
      expect(quote.unitCost, const Money(1000));
    },
  );
}
