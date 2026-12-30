import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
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

  Future<
    ({
      String merchantId,
      String branchId,
      Unit piece,
      Unit kg,
      Product raw,
      Product semi,
      Product finished,
    })
  >
  bootFactoryInSar() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: ActivationPayload.demoCodeFor(
        BusinessPreset.factoryOperations,
      ),
      deviceName: 'BOM Station',
      ownerPin: '7416',
      customPreset: BusinessPreset.factoryOperations,
    );
    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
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
      settings.copyWith(currency: 'SAR', manufacturingEnabled: true),
      branchId: branch.id,
    );

    final productRepo = getIt<ProductRepository>();
    await productRepo.seedDefaultsIfEmpty(
      BusinessPreset.factoryOperations,
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final units = await productRepo.getUnits(
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final piece = units.firstWhere((u) => u.scale == 1);
    final kg = units.firstWhere((u) => u.scale == 1000);

    final raw = await productRepo.saveProduct(
      Product(
        id: 'p-raw',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'خام بلاستيك',
        baseUnit: kg,
        defaultSellingPrice: const Money(0, currency: Currency.sar),
        purchaseCost: const Money(2000, currency: Currency.sar),
        itemType: ProductItemType.rawMaterial,
        isSellable: false,
      ),
      branchId: branch.id,
      initialStock: const Quantity(10000, scale: 1000),
      initialCost: const Money(2500, currency: Currency.sar), // Live MWA = 25.00
    );
    final semi = await productRepo.saveProduct(
      Product(
        id: 'p-semi',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'هيكل نصف مصنّع',
        baseUnit: piece,
        defaultSellingPrice: const Money(0, currency: Currency.sar),
        purchaseCost: const Money(4000, currency: Currency.sar),
        itemType: ProductItemType.semiFinished,
        isSellable: false,
      ),
      branchId: branch.id,
    );
    final finished = await productRepo.saveProduct(
      Product(
        id: 'p-fin',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'علبة منتج نهائي',
        baseUnit: piece,
        defaultSellingPrice: const Money(10000, currency: Currency.sar),
        purchaseCost: const Money(0, currency: Currency.sar),
        itemType: ProductItemType.finishedGood,
        isSellable: true,
      ),
      branchId: branch.id,
    );

    return (
      merchantId: merchant.id,
      branchId: branch.id,
      piece: piece,
      kg: kg,
      raw: raw,
      semi: semi,
      finished: finished,
    );
  }

  test(
    'saves BOM, hydrates live MWA cost in SAR, rejects circular multi-level dependency, and archives',
    () async {
      final f = await bootFactoryInSar();
      final bomRepo = getIt<BomRepository>();

      // semi depends on 2.000 kg of raw (live MWA = 25.00 SAR/kg -> 50.00 + 5.00 overhead = 55.00 SAR)
      final semiBom = await bomRepo.saveBom(
        BillOfMaterial(
          id: 'bom-semi',
          merchantId: f.merchantId,
          branchId: f.branchId,
          outputProductId: f.semi.id,
          outputUnitId: f.piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة نصف مصنّع',
          standardOverhead: const Money(500, currency: Currency.sar),
          items: [
            BomItem(
              id: 'bi-1',
              bomId: 'bom-semi',
              materialProductId: f.raw.id,
              unitId: f.kg.id,
              quantity: const Quantity(2000, scale: 1000),
            ),
          ],
        ),
      );
      expect(semiBom.version, 1);
      expect(semiBom.items.single.materialUnitCost, const Money(2500, currency: Currency.sar));

      final estimate = await bomRepo.estimateBomCost(
        semiBom.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(estimate.totalBatchCost, const Money(5500, currency: Currency.sar));
      expect(estimate.unitStandardCost, const Money(5500, currency: Currency.sar));

      // finished depends on semi
      await bomRepo.saveBom(
        BillOfMaterial(
          id: 'bom-fin',
          merchantId: f.merchantId,
          branchId: f.branchId,
          outputProductId: f.finished.id,
          outputUnitId: f.piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة المنتج التام',
          standardOverhead: const Money(1000, currency: Currency.sar),
          items: [
            BomItem(
              id: 'bi-2',
              bomId: 'bom-fin',
              materialProductId: f.semi.id,
              unitId: f.piece.id,
              quantity: const Quantity(1, scale: 1),
            ),
          ],
        ),
      );

      // Trying to make raw depend on finished creates cycle: raw -> finished -> semi -> raw
      await expectLater(
        () => bomRepo.saveBom(
          BillOfMaterial(
            id: 'bom-cycle',
            merchantId: f.merchantId,
            branchId: f.branchId,
            outputProductId: f.raw.id,
            outputUnitId: f.kg.id,
            outputQuantity: const Quantity(1000, scale: 1000),
            name: 'دورة غير صالحة',
            standardOverhead: const Money(0, currency: Currency.sar),
            items: [
              BomItem(
                id: 'bi-c',
                bomId: 'bom-cycle',
                materialProductId: f.finished.id,
                unitId: f.piece.id,
                quantity: const Quantity(1, scale: 1),
              ),
            ],
          ),
        ),
        throwsA(isA<StateError>()),
      );

      await bomRepo.archiveBom(
        semiBom.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      final activeOnly = await bomRepo.getBoms(
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(activeOnly.map((b) => b.id), isNot(contains(semiBom.id)));
      final withArchived = await bomRepo.getBoms(
        merchantId: f.merchantId,
        branchId: f.branchId,
        includeInactive: true,
      );
      expect(withArchived.any((b) => b.id == semiBom.id && !b.isActive), isTrue);
    },
  );

  test(
    'spawns new version when requested or when BOM is referenced by a production order, and enforces RBAC',
    () async {
      final f = await bootFactoryInSar();
      final bomRepo = getIt<BomRepository>();

      final v1 = await bomRepo.saveBom(
        BillOfMaterial(
          id: 'bom-v1',
          merchantId: f.merchantId,
          branchId: f.branchId,
          outputProductId: f.finished.id,
          outputUnitId: f.piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة الإصدار الأول',
          standardOverhead: const Money(300, currency: Currency.sar),
          items: [
            BomItem(
              id: 'bi-v1',
              bomId: 'bom-v1',
              materialProductId: f.raw.id,
              unitId: f.kg.id,
              quantity: const Quantity(1000, scale: 1000),
            ),
          ],
        ),
      );
      expect(v1.version, 1);

      // Reference v1 in production_orders
      await db
          .into(db.productionOrders)
          .insert(
            ProductionOrdersCompanion.insert(
              id: 'po-ref-v1',
              merchantId: f.merchantId,
              branchId: f.branchId,
              orderNumber: 'PO-0001',
              bomId: Value(v1.id),
              outputProductId: f.finished.id,
              outputUnitId: f.piece.id,
              plannedQuantityValue: BigInt.one,
            ),
          );

      // Saving v1 now automatically creates v2 and preserves v1 untouched
      final v2 = await bomRepo.saveBom(
        v1.copyWith(name: 'وصفة الإصدار الثاني'),
      );
      expect(v2.id, isNot(v1.id));
      expect(v2.version, 2);
      expect(v2.isActive, isTrue);

      final reloadedV1 = await bomRepo.getBomById(
        v1.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(reloadedV1!.name, 'وصفة الإصدار الأول');
      expect(reloadedV1.isActive, isFalse);

      // Explicit new version
      final v3 = await bomRepo.saveBom(
        v2.copyWith(name: 'وصفة الإصدار الثالث'),
        createNewVersion: true,
      );
      expect(v3.version, 3);

      // RBAC: cashier cannot save BOM
      final cashier = await getIt<StaffRepository>().createStaffMember(
        merchantId: f.merchantId,
        branchId: f.branchId,
        name: 'Cashier',
        role: UserRole.cashier,
        pin: '4781',
      );
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: cashier.id,
          pin: '4781',
        ),
        isTrue,
      );
      await expectLater(
        () => bomRepo.saveBom(v3.copyWith(name: 'ممنوع')),
        throwsA(isA<StateError>()),
      );
    },
  );
}
