import 'package:drift/drift.dart' hide isNotNull, isNull;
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
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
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

  test(
    'non-sellable raw materials stay hidden from POS catalog and scan match while visible in products list',
    () async {
      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'Factory POS',
        ownerPin: '7416',
        customPreset: BusinessPreset.factoryOperations,
      );
      final merchant =
          (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final owner = (await db.select(db.users).get()).singleWhere(
        (u) => u.role == 'owner',
      );
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: owner.id,
          pin: '7416',
        ),
        isTrue,
      );

      final repo = getIt<ProductRepository>();
      await repo.seedDefaultsIfEmpty(
        BusinessPreset.factoryOperations,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final piece = (await repo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      )).firstWhere((u) => u.scale == 1);

      await repo.saveProduct(
        Product(
          id: 'raw-1',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'صبغة خام',
          barcode: 'RAW-001',
          baseUnit: piece,
          defaultSellingPrice: const Money(0),
          purchaseCost: const Money(1200),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
          reorderLevel: const Quantity(5, scale: 1),
        ),
        branchId: branch.id,
      );
      await repo.saveProduct(
        Product(
          id: 'fin-1',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'كرتونة جاهزة',
          barcode: 'FIN-001',
          baseUnit: piece,
          defaultSellingPrice: const Money(3500),
          purchaseCost: const Money(2000),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      final all = await repo.getProducts(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(all.length, 2);
      final loadedRaw = all.singleWhere((p) => p.id == 'raw-1');
      expect(loadedRaw.itemType, ProductItemType.rawMaterial);
      expect(loadedRaw.isSellable, isFalse);
      expect(loadedRaw.reorderLevel, const Quantity(5, scale: 1));

      final paged = repo as PagedProductRepository;
      final page = await paged.getCatalogPage(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(page.products.map((p) => p.id), ['fin-1']);

      expect(
        await paged.findScanMatch(
          'RAW-001',
          merchantId: merchant.id,
          branchId: branch.id,
        ),
        isNull,
      );
      expect(
        (await paged.findScanMatch(
          'FIN-001',
          merchantId: merchant.id,
          branchId: branch.id,
        ))?.product.id,
        'fin-1',
      );
    },
  );

  test(
    'v39 backup and restore roundtrips warehouses, transfers, item types, and settings flags',
    () async {
      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.generalTrade,
        ),
        deviceName: 'Factory Main',
        ownerPin: '7416',
        customPreset: BusinessPreset.generalTrade,
      );
      final merchant =
          (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final owner = (await db.select(db.users).get()).singleWhere(
        (u) => u.role == 'owner',
      );
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: owner.id,
          pin: '7416',
        ),
        isTrue,
      );

      final settingsRepo = getIt<SettingsRepository>();
      final settings = await settingsRepo.getSettings(
        merchant.id,
        branchId: branch.id,
      );
      await settingsRepo.saveSettings(
        settings.copyWith(
          manufacturingEnabled: true,
          multiWarehouseEnabled: true,
        ),
        branchId: branch.id,
      );

      final productRepo = getIt<ProductRepository>();
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.generalTrade,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final piece = (await productRepo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      )).firstWhere((u) => u.scale == 1);
      final raw = await productRepo.saveProduct(
        Product(
          id: 'p-bkp-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مادة خام للتصنيع',
          baseUnit: piece,
          defaultSellingPrice: const Money(0),
          purchaseCost: const Money(400),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
          reorderLevel: const Quantity(12, scale: 1),
        ),
        branchId: branch.id,
      );

      final whRepo = getIt<WarehouseRepository>();
      final w1 = await whRepo.saveWarehouse(
        Warehouse(
          id: 'w-bkp-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن الخامات',
          warehouseType: WarehouseType.rawMaterials,
          isDefault: true,
        ),
      );
      final w2 = await whRepo.saveWarehouse(
        Warehouse(
          id: 'w-bkp-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن التام',
          warehouseType: WarehouseType.finishedGoods,
        ),
      );
      await whRepo.adjustWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: w1.id,
        productId: raw.id,
        delta: const Quantity(20, scale: 1),
      );
      await whRepo.transferBetweenWarehouses(
        merchantId: merchant.id,
        branchId: branch.id,
        fromWarehouseId: w1.id,
        toWarehouseId: w2.id,
        productId: raw.id,
        quantity: const Quantity(5, scale: 1),
      );

      final package = await BackupSerializer(db).serialize(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(package.manifest.schemaVersion, BackupManifest.currentSchemaVersion);
      expect(package.data['warehouses']!.length, 2);
      expect(package.data['warehouseStockLevels']!.length, 2);
      expect(package.data['warehouseTransfers']!.length, 1);

      // Modify state then restore back onto the same enrolled device DB
      await (db.update(db.merchantSettings)
            ..where((s) => s.merchantId.equals(merchant.id)))
          .write(
            const MerchantSettingsCompanion(
              manufacturingEnabled: Value(false),
              multiWarehouseEnabled: Value(false),
            ),
          );
      await db.delete(db.warehouseTransfers).go();
      await db.delete(db.warehouseStockLevels).go();
      await db.delete(db.warehouses).go();

      await BackupDeserializer.forTesting(
        db,
        credentials: testStaffPinCredentials(db),
      ).restore(package);

      final restoredSettings = await (db.select(
        db.merchantSettings,
      )..where((s) => s.merchantId.equals(merchant.id))).getSingle();
      expect(restoredSettings.manufacturingEnabled, isTrue);
      expect(restoredSettings.multiWarehouseEnabled, isTrue);

      final restoredProduct = await (db.select(
        db.products,
      )..where((p) => p.id.equals('p-bkp-raw'))).getSingle();
      expect(restoredProduct.itemType, 'raw_material');
      expect(restoredProduct.isSellable, isFalse);
      expect(restoredProduct.reorderLevelValue, BigInt.from(12));

      expect((await db.select(db.warehouses).get()).length, 2);
      expect(
        (await db.select(db.warehouseStockLevels).get()).length,
        2,
      );
      expect(
        (await db.select(db.warehouseTransfers).get()).length,
        1,
      );
    },
  );
}
