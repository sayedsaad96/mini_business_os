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
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/warehouse_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/work_order.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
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
      Product finished,
      BillOfMaterial bom,
      Warehouse rawWh,
      Warehouse finWh,
    })
  >
  bootFactoryInSar() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: ActivationPayload.demoCodeFor(
        BusinessPreset.factoryOperations,
      ),
      deviceName: 'WO Station',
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

    // 20.000 kg @ 20.00 SAR/kg
    final raw = await productRepo.saveProduct(
      Product(
        id: 'p-raw',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'خام ألومنيوم',
        baseUnit: kg,
        defaultSellingPrice: const Money(0, currency: Currency.sar),
        purchaseCost: const Money(2000, currency: Currency.sar),
        itemType: ProductItemType.rawMaterial,
        isSellable: false,
      ),
      branchId: branch.id,
      initialStock: const Quantity(20000, scale: 1000),
      initialCost: const Money(2000, currency: Currency.sar),
    );
    final finished = await productRepo.saveProduct(
      Product(
        id: 'p-fin',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'إطار ألومنيوم جاهز',
        baseUnit: piece,
        defaultSellingPrice: const Money(15000, currency: Currency.sar),
        purchaseCost: const Money(0, currency: Currency.sar),
        itemType: ProductItemType.finishedGood,
        isSellable: true,
      ),
      branchId: branch.id,
    );

    final whRepo = getIt<WarehouseRepository>();
    final rawWh = await whRepo.saveWarehouse(
      Warehouse(
        id: 'wh-raw',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مخزن الخامات',
        warehouseType: WarehouseType.rawMaterials,
      ),
    );
    final finWh = await whRepo.saveWarehouse(
      Warehouse(
        id: 'wh-fin',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مخزن المنتج التام',
        warehouseType: WarehouseType.finishedGoods,
        isDefault: true,
      ),
    );
    await whRepo.adjustWarehouseStock(
      merchantId: merchant.id,
      branchId: branch.id,
      warehouseId: rawWh.id,
      productId: raw.id,
      delta: const Quantity(20000, scale: 1000),
    );

    final bom = await getIt<BomRepository>().saveBom(
      BillOfMaterial(
        id: 'bom-frame',
        merchantId: merchant.id,
        branchId: branch.id,
        outputProductId: finished.id,
        outputUnitId: piece.id,
        outputQuantity: const Quantity(1, scale: 1),
        name: 'وصفة إطار ألومنيوم',
        standardOverhead: const Money(0, currency: Currency.sar),
        items: [
          BomItem(
            id: 'bi-raw',
            bomId: 'bom-frame',
            materialProductId: raw.id,
            unitId: kg.id,
            quantity: const Quantity(1500, scale: 1000), // 1.500 kg/pc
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
      finished: finished,
      bom: bom,
      rawWh: rawWh,
      finWh: finWh,
    );
  }

  test(
    'runs complete SAR work order lifecycle with extra issue, excess return, overhead, scrap, and MWA update',
    () async {
      final f = await bootFactoryInSar();
      final woRepo = getIt<WorkOrderRepository>();

      // Plan 4 pcs -> requires 4 * 1.500 kg = 6.000 kg @ 20.00 SAR = 120.00 SAR
      final draft = await woRepo.createWorkOrder(
        merchantId: f.merchantId,
        branchId: f.branchId,
        bomId: f.bom.id,
        outputProductId: f.finished.id,
        outputUnitId: f.piece.id,
        plannedQuantity: const Quantity(4, scale: 1),
        sourceWarehouseId: f.rawWh.id,
        targetWarehouseId: f.finWh.id,
        batchCode: 'BATCH-2026-01',
      );
      expect(draft.orderNumber, 'WO-0001');
      expect(draft.isDraft, isTrue);
      expect(draft.hasShortages, isFalse);
      expect(
        draft.materials.single.plannedQuantity,
        const Quantity(6000, scale: 1000),
      );

      // Start & issue 6.000 kg -> 120.00 SAR material cost, 14.000 kg left
      final started = await woRepo.startAndIssueMaterials(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      expect(started.isInProgress, isTrue);
      expect(
        started.materialCost,
        const Money(12000, currency: Currency.sar),
      );

      // Issue extra 2.000 kg (+40.00 SAR -> 160.00 SAR, 12.000 kg left)
      await woRepo.issueAdditionalMaterial(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        materialProductId: f.raw.id,
        quantity: const Quantity(2000, scale: 1000),
      );
      // Return excess 1.000 kg (-20.00 SAR -> 140.00 SAR, 13.000 kg left)
      await woRepo.returnMaterial(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        materialProductId: f.raw.id,
        quantity: const Quantity(1000, scale: 1000),
      );

      // Add labor (50.00 SAR) + utilities (20.00 SAR) -> remove utilities -> 50.00 SAR overhead
      final withLabor = await woRepo.addCost(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        costType: WorkOrderCostType.labor,
        description: 'أجور تصنيع',
        amount: const Money(5000, currency: Currency.sar),
      );
      final withUtil = await woRepo.addCost(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        costType: WorkOrderCostType.utilities,
        description: 'كهرباء',
        amount: const Money(2000, currency: Currency.sar),
      );
      expect(withLabor.overheadCost, const Money(5000, currency: Currency.sar));
      expect(withUtil.overheadCost, const Money(7000, currency: Currency.sar));
      final utilCost = withUtil.costs.firstWhere(
        (c) => c.costType == WorkOrderCostType.utilities,
      );
      await woRepo.removeCost(
        orderId: draft.id,
        costId: utilCost.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );

      // Complete: 3 good pcs + 1 scrap pc. Total cost = 140 + 50 = 190.00 SAR / 3 = 63.33 SAR/pc
      final completed = await woRepo.completeWorkOrder(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        producedQuantity: const Quantity(3, scale: 1),
        scrapQuantity: const Quantity(1, scale: 1),
      );
      expect(completed.isCompleted, isTrue);
      expect(completed.materialCost, const Money(14000, currency: Currency.sar));
      expect(completed.overheadCost, const Money(5000, currency: Currency.sar));
      expect(completed.totalCost, const Money(19000, currency: Currency.sar));
      expect(completed.unitCost, const Money(6333, currency: Currency.sar));

      // Verify raw stock = 13.000 kg
      final rawStock = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals(f.raw.id)))
          .getSingle();
      expect(rawStock.currentQuantityValue, BigInt.from(13000));

      // Verify finished stock = 3 pcs, averageCost = 6333
      final finStock = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals(f.finished.id)))
          .getSingle();
      expect(finStock.currentQuantityValue, BigInt.from(3));
      expect(finStock.averageCost, 6333);

      // Verify target warehouse credited 3 pcs
      final whStock = (await getIt<WarehouseRepository>().getWarehouseStock(
        merchantId: f.merchantId,
        branchId: f.branchId,
        warehouseId: f.finWh.id,
      )).single;
      expect(whStock.currentQuantity, const Quantity(3, scale: 1));

      // Verify Products.purchaseCost updated
      final updatedProd = await (db.select(db.products)
            ..where((p) => p.id.equals(f.finished.id)))
          .getSingle();
      expect(updatedProd.purchaseCost, 6333);

      // Reject mutations on completed order
      await expectLater(
        () => woRepo.cancelWorkOrder(
          orderId: completed.id,
          merchantId: f.merchantId,
          branchId: f.branchId,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('rejects mismatched recipes, warehouse overrides and foreign costs before posting', () async {
    final f = await bootFactoryInSar();
    final repo = getIt<WorkOrderRepository>();
    await expectLater(() => repo.createWorkOrder(
      merchantId: f.merchantId,
      branchId: f.branchId,
      bomId: f.bom.id,
      outputProductId: f.raw.id,
      outputUnitId: f.kg.id,
      plannedQuantity: const Quantity(1000, scale: 1000),
    ), throwsStateError);
    final draft = await repo.createWorkOrder(
      merchantId: f.merchantId,
      branchId: f.branchId,
      bomId: f.bom.id,
      outputProductId: f.finished.id,
      outputUnitId: f.piece.id,
      plannedQuantity: const Quantity(1),
    );
    await expectLater(() => repo.startAndIssueMaterials(
      merchantId: f.merchantId,
      branchId: f.branchId,
      orderId: draft.id,
      warehouseId: 'unavailable-warehouse',
    ), throwsStateError);
    await expectLater(() => repo.addCost(
      merchantId: f.merchantId,
      branchId: f.branchId,
      orderId: draft.id,
      costType: WorkOrderCostType.labor,
      description: 'Labor',
      amount: const Money(100, currency: Currency.egp),
    ), throwsArgumentError);
    expect((await db.select(db.productionOrders).getSingle()).status, 'draft');
    expect(await db.select(db.productionOrderCosts).get(), isEmpty);
    expect(await (db.select(db.stockMovements)
        ..where((m) => m.referenceId.equals(draft.id))).get(), isEmpty);
  });

  test(
    'cancelling an in-progress work order returns net-issued materials and enforces RBAC',
    () async {
      final f = await bootFactoryInSar();
      final woRepo = getIt<WorkOrderRepository>();

      final draft = await woRepo.createWorkOrder(
        merchantId: f.merchantId,
        branchId: f.branchId,
        bomId: f.bom.id,
        outputProductId: f.finished.id,
        outputUnitId: f.piece.id,
        plannedQuantity: const Quantity(2, scale: 1), // 3.000 kg
        sourceWarehouseId: f.rawWh.id,
      );
      await woRepo.startAndIssueMaterials(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
      );
      final rawMid = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals(f.raw.id)))
          .getSingle();
      expect(rawMid.currentQuantityValue, BigInt.from(17000));

      final cancelled = await woRepo.cancelWorkOrder(
        orderId: draft.id,
        merchantId: f.merchantId,
        branchId: f.branchId,
        reason: 'إلغاء العميل للطلبية',
      );
      expect(cancelled.isCancelled, isTrue);

      final rawAfter = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals(f.raw.id)))
          .getSingle();
      expect(rawAfter.currentQuantityValue, BigInt.from(20000));

      final returnMoves = await (db.select(db.stockMovements)
            ..where(
              (m) =>
                  m.referenceId.equals(draft.id) &
                  m.movementType.equals(
                    StockMovementType.productionReturn.toDbString(),
                  ),
            ))
          .get();
      expect(returnMoves.length, 1);

      // Cashier cannot create work orders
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
        () => woRepo.createWorkOrder(
          merchantId: f.merchantId,
          branchId: f.branchId,
          bomId: f.bom.id,
          outputProductId: f.finished.id,
          outputUnitId: f.piece.id,
          plannedQuantity: const Quantity(1, scale: 1),
        ),
        throwsA(isA<StateError>()),
      );
    },
  );
}
