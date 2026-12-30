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
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/warehouse_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/mrp_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_cubit.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_state.dart';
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
      Product pack,
      Product finished,
      BillOfMaterial bom,
      Supplier supplier,
      Warehouse whMain,
      Warehouse whEmpty,
    })
  >
  seedFactory() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: ActivationPayload.demoCodeFor(
        BusinessPreset.factoryOperations,
      ),
      deviceName: 'MRP Station',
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
      settings.copyWith(
        currency: 'SAR',
        manufacturingEnabled: true,
        multiWarehouseEnabled: true,
      ),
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
        id: 'mrp-raw',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'خام ستانلس',
        baseUnit: kg,
        defaultSellingPrice: const Money(0, currency: Currency.sar),
        purchaseCost: const Money(2500, currency: Currency.sar),
        itemType: ProductItemType.rawMaterial,
        isSellable: false,
      ),
      branchId: branch.id,
    );
    final pack = await productRepo.saveProduct(
      Product(
        id: 'mrp-pack',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'كرتونة تغليف',
        baseUnit: piece,
        defaultSellingPrice: const Money(0, currency: Currency.sar),
        purchaseCost: const Money(300, currency: Currency.sar),
        itemType: ProductItemType.packaging,
        isSellable: false,
        reorderLevel: const Quantity(10, scale: 1),
      ),
      branchId: branch.id,
      initialStock: const Quantity(4, scale: 1),
      initialCost: const Money(300, currency: Currency.sar),
    );
    final finished = await productRepo.saveProduct(
      Product(
        id: 'mrp-fin',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'خزان ستانلس',
        baseUnit: piece,
        defaultSellingPrice: const Money(50000, currency: Currency.sar),
        purchaseCost: const Money(0, currency: Currency.sar),
        itemType: ProductItemType.finishedGood,
        isSellable: true,
      ),
      branchId: branch.id,
    );

    final partyRepo = getIt<PartyRepository>();
    await partyRepo.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
    final supplier = Supplier(
      id: 'sup-steel',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'مورد المعادن الحديث',
      currentBalance: const Money(0, currency: Currency.sar),
    );
    await partyRepo.saveSupplier(supplier, branchId: branch.id);

    // Seed an initial purchase for 2.000 kg @ 25.00 SAR to establish lastSupplier + MWA stock
    final seedPurchase = getIt<PurchaseFormCubit>();
    await seedPurchase.init(merchantId: merchant.id, branchId: branch.id);
    seedPurchase.setSupplier(supplier);
    seedPurchase.setPaymentMode(PurchasePaymentMode.credit);
    seedPurchase.addItem(
      raw,
      unit: kg,
      quantity: const Quantity(2000, scale: 1000),
      customCost: const Money(2500, currency: Currency.sar),
    );
    await seedPurchase.submitPurchase(
      merchantId: merchant.id,
      branchId: branch.id,
      notes: 'رصيد مبدئي',
    );
    expect(seedPurchase.state.status, PurchaseFormStatus.success);
    await seedPurchase.close();

    final whRepo = getIt<WarehouseRepository>();
    final whMain = await whRepo.saveWarehouse(
      Warehouse(
        id: 'wh-main',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'المخزن الرئيسي',
        warehouseType: WarehouseType.rawMaterials,
        isDefault: true,
      ),
    );
    final whEmpty = await whRepo.saveWarehouse(
      Warehouse(
        id: 'wh-empty',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مخزن الخط الثاني',
        warehouseType: WarehouseType.wip,
      ),
    );
    await whRepo.adjustWarehouseStock(
      merchantId: merchant.id,
      branchId: branch.id,
      warehouseId: whMain.id,
      productId: raw.id,
      delta: const Quantity(2000, scale: 1000),
    );

    final bom = await getIt<BomRepository>().saveBom(
      BillOfMaterial(
        id: 'bom-tank',
        merchantId: merchant.id,
        branchId: branch.id,
        outputProductId: finished.id,
        outputUnitId: piece.id,
        outputQuantity: const Quantity(1, scale: 1),
        name: 'وصفة خزان ستانلس',
        standardOverhead: const Money(0, currency: Currency.sar),
        items: [
          BomItem(
            id: 'bi-raw',
            bomId: 'bom-tank',
            materialProductId: raw.id,
            unitId: kg.id,
            quantity: const Quantity(3000, scale: 1000), // 3 kg/pc
          ),
        ],
      ),
    );

    return (
      merchantId: merchant.id,
      branchId: branch.id,
      piece: piece,
      kg: kg,
      raw: raw,
      pack: pack,
      finished: finished,
      bom: bom,
      supplier: supplier,
      whMain: whMain,
      whEmpty: whEmpty,
    );
  }

  test(
    'aggregates open order shortages, respects warehouse filter, and clears shortage after prefilled purchase',
    () async {
      final f = await seedFactory();
      final woRepo = getIt<WorkOrderRepository>();
      final mrpRepo = getIt<MrpRepository>();

      // Draft order needing 2 * 3 kg = 6.000 kg (branch has 2.000 kg => shortage 4.000 kg)
      final wo = await woRepo.createWorkOrder(
        merchantId: f.merchantId,
        branchId: f.branchId,
        bomId: f.bom.id,
        outputProductId: f.finished.id,
        outputUnitId: f.piece.id,
        plannedQuantity: const Quantity(2, scale: 1),
        sourceWarehouseId: f.whMain.id,
      );

      final branchPlan = await mrpRepo.calculateRequirements(
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(branchPlan.openWorkOrderCount, 1);
      expect(branchPlan.shortageItems.length, 1);
      final rawShortage = branchPlan.shortageItems.single;
      expect(rawShortage.materialProductId, f.raw.id);
      expect(rawShortage.netShortage, const Quantity(4000, scale: 1000));
      expect(rawShortage.lastSupplierId, f.supplier.id);
      expect(rawShortage.lastSupplierName, f.supplier.name);
      expect(rawShortage.drivingOrderNumbers, [wo.orderNumber]);

      // Reorder alert for packaging (4 in stock vs 10 reorder level => gap 6)
      expect(branchPlan.reorderAlertItems.length, 1);
      expect(branchPlan.reorderAlertItems.single.materialProductId, f.pack.id);
      expect(
        branchPlan.reorderAlertItems.single.recommendedPurchaseQuantity,
        const Quantity(6, scale: 1),
      );

      // Empty warehouse sees 0 available -> full 6.000 kg shortage
      final whPlan = await mrpRepo.calculateRequirements(
        merchantId: f.merchantId,
        branchId: f.branchId,
        warehouseId: f.whEmpty.id,
      );
      final whRaw = whPlan.shortageItems.firstWhere(
        (i) => i.materialProductId == f.raw.id,
      );
      expect(whRaw.availableStock, const Quantity(0, scale: 1000));
      expect(whRaw.netShortage, const Quantity(6000, scale: 1000));

      // Round-trip: prefill purchase for raw shortage -> submit -> shortage clears
      final prefill = branchPlan.toPurchasePrefill(
        materialProductIds: {f.raw.id},
        notes: 'شراء من MRP',
      );
      expect(prefill.supplierId, f.supplier.id);
      final purchaseCubit = getIt<PurchaseFormCubit>();
      await purchaseCubit.init(
        merchantId: f.merchantId,
        branchId: f.branchId,
        prefill: prefill,
      );
      expect(purchaseCubit.state.selectedSupplier?.id, f.supplier.id);
      expect(purchaseCubit.state.cart.items.length, 1);
      purchaseCubit.setPaymentMode(PurchasePaymentMode.credit);
      await purchaseCubit.submitPurchase(
        merchantId: f.merchantId,
        branchId: f.branchId,
        notes: 'شراء من MRP',
      );
      expect(purchaseCubit.state.status, PurchaseFormStatus.success);
      await purchaseCubit.close();

      final afterPlan = await mrpRepo.calculateRequirements(
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(afterPlan.shortageItems, isEmpty);
    },
  );
}
