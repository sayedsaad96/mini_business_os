import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/files/export_destination.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_access_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/warehouse_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/work_order.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/mrp_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_order_detail_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_cubit.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_state.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/settings/domain/repositories/settings_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'full multi-warehouse factory journey: BOM -> MRP -> Purchase -> Work Order -> Sale -> Reports -> PDF -> Backup/Restore',
    () async {
      // 1. Boot factory in SAR with manufacturing & multi-warehouse enabled
      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'Factory E2E',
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

      final partyRepo = getIt<PartyRepository>();
      await partyRepo.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
      final customer = (await partyRepo.getCustomers(
        merchantId: merchant.id,
        branchId: branch.id,
      )).first;
      final account = (await partyRepo.getMoneyAccounts(
        merchantId: merchant.id,
        branchId: branch.id,
      )).first;
      final supplier = Supplier(
        id: 'e2e-sup',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مورد الخامات الصناعية',
        currentBalance: const Money(0, currency: Currency.sar),
      );
      await partyRepo.saveSupplier(supplier, branchId: branch.id);

      // 2. Create 3 warehouses and transfer stock
      final whRepo = getIt<WarehouseRepository>();
      final whRaw = await whRepo.saveWarehouse(
        Warehouse(
          id: 'e2e-wh-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن الخامات',
          warehouseType: WarehouseType.rawMaterials,
        ),
      );
      final whWip = await whRepo.saveWarehouse(
        Warehouse(
          id: 'e2e-wh-wip',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن الإنتاج الجاري',
          warehouseType: WarehouseType.wip,
        ),
      );
      final whFin = await whRepo.saveWarehouse(
        Warehouse(
          id: 'e2e-wh-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن التام',
          warehouseType: WarehouseType.finishedGoods,
          isDefault: true,
        ),
      );

      // 3. Create raw material, semi-finished sub-assembly, finished good
      final raw = await productRepo.saveProduct(
        Product(
          id: 'e2e-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'لوح صاج',
          baseUnit: kg,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(1000, currency: Currency.sar),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
      );
      final semi = await productRepo.saveProduct(
        Product(
          id: 'e2e-semi',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'هيكل داخلي',
          baseUnit: piece,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(2000, currency: Currency.sar),
          itemType: ProductItemType.semiFinished,
          isSellable: false,
        ),
        branchId: branch.id,
        initialStock: const Quantity(2, scale: 1),
        initialCost: const Money(2000, currency: Currency.sar),
      );
      final fin = await productRepo.saveProduct(
        Product(
          id: 'e2e-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'خزانة معدنية',
          baseUnit: piece,
          defaultSellingPrice: const Money(20000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      // Seed initial raw purchase: 2.000 kg @ 10.00 SAR => sets lastSupplier
      final initPurchase = getIt<PurchaseFormCubit>();
      await initPurchase.init(merchantId: merchant.id, branchId: branch.id);
      initPurchase.setSupplier(supplier);
      initPurchase.setPaymentMode(PurchasePaymentMode.credit);
      initPurchase.addItem(
        raw,
        unit: kg,
        quantity: const Quantity(2000, scale: 1000),
        customCost: const Money(1000, currency: Currency.sar),
      );
      await initPurchase.submitPurchase(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(initPurchase.state.status, PurchaseFormStatus.success);
      await initPurchase.close();

      await whRepo.adjustWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whRaw.id,
        productId: raw.id,
        delta: const Quantity(2000, scale: 1000),
      );
      await whRepo.transferBetweenWarehouses(
        merchantId: merchant.id,
        branchId: branch.id,
        fromWarehouseId: whRaw.id,
        toWarehouseId: whWip.id,
        productId: raw.id,
        quantity: const Quantity(500, scale: 1000),
        notes: 'تحويل تجريبي للخط',
      );
      expect(
        (await whRepo.getWarehouseTransfers(
          merchantId: merchant.id,
          branchId: branch.id,
        )).length,
        1,
      );

      // 4. Create 2-level BOM + confirm cycle rejection
      final bomRepo = getIt<BomRepository>();
      final semiBom = await bomRepo.saveBom(
        BillOfMaterial(
          id: 'e2e-bom-semi',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: semi.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة هيكل داخلي',
          standardOverhead: const Money(500, currency: Currency.sar),
          items: [
            BomItem(
              id: 'e2e-bi-raw',
              bomId: 'e2e-bom-semi',
              materialProductId: raw.id,
              unitId: kg.id,
              quantity: const Quantity(2000, scale: 1000), // 2 kg
              wasteAllowanceBps: 1000, // +10% => 2.2 kg
            ),
          ],
        ),
      );
      final finBom = await bomRepo.saveBom(
        BillOfMaterial(
          id: 'e2e-bom-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: fin.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة خزانة معدنية',
          standardOverhead: const Money(1000, currency: Currency.sar), // 10 SAR/pc
          items: [
            BomItem(
              id: 'e2e-bi-semi',
              bomId: 'e2e-bom-fin',
              materialProductId: semi.id,
              unitId: piece.id,
              quantity: const Quantity(1, scale: 1),
            ),
            BomItem(
              id: 'e2e-bi-raw2',
              bomId: 'e2e-bom-fin',
              materialProductId: raw.id,
              unitId: kg.id,
              quantity: const Quantity(3000, scale: 1000), // 3 kg
            ),
          ],
        ),
      );
      await expectLater(
        () => bomRepo.saveBom(
          BillOfMaterial(
            id: 'e2e-cycle',
            merchantId: merchant.id,
            branchId: branch.id,
            outputProductId: raw.id,
            outputUnitId: kg.id,
            outputQuantity: const Quantity(1000, scale: 1000),
            name: 'دورة غير صالحة',
            standardOverhead: const Money(0, currency: Currency.sar),
            items: [
              BomItem(
                id: 'e2e-bi-cyc',
                bomId: 'e2e-cycle',
                materialProductId: fin.id,
                unitId: piece.id,
                quantity: const Quantity(1, scale: 1),
              ),
            ],
          ),
        ),
        throwsA(isA<StateError>()),
      );
      expect(semiBom.items.length, 1);

      // 5. Draft Work Order for 2 pcs -> needs 2 semi (avail) + 6 kg raw (2 kg avail => 4 kg shortage)
      final woRepo = getIt<WorkOrderRepository>();
      final draft = await woRepo.createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: finBom.id,
        outputProductId: fin.id,
        outputUnitId: piece.id,
        plannedQuantity: const Quantity(2, scale: 1),
        sourceWarehouseId: whRaw.id,
        targetWarehouseId: whFin.id,
        batchCode: 'LOT-E2E-01',
        expiryDate: DateTime.utc(2027, 6, 30),
      );

      final mrpRepo = getIt<MrpRepository>();
      final mrpBefore = await mrpRepo.calculateRequirements(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(mrpBefore.shortageItems.single.materialProductId, raw.id);
      expect(
        mrpBefore.shortageItems.single.netShortage,
        const Quantity(4000, scale: 1000),
      );
      expect(mrpBefore.shortageItems.single.lastSupplierId, supplier.id);

      // Convert shortage to prefilled purchase -> submit -> shortage becomes 0
      final prefill = mrpBefore.toPurchasePrefill(materialProductIds: {raw.id});
      final shortagePurchase = getIt<PurchaseFormCubit>();
      await shortagePurchase.init(
        merchantId: merchant.id,
        branchId: branch.id,
        prefill: prefill,
      );
      shortagePurchase.setPaymentMode(PurchasePaymentMode.credit);
      await shortagePurchase.submitPurchase(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(shortagePurchase.state.status, PurchaseFormStatus.success);
      await shortagePurchase.close();

      final mrpAfter = await mrpRepo.calculateRequirements(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(mrpAfter.shortageItems, isEmpty);

      // 6. Start, adjust materials, add overhead, complete (2 good pcs)
      Future<WorkOrder> startOrder() => woRepo.startAndIssueMaterials(
        orderId: draft.id,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      // Half a kg is still assigned to WIP. A failed start must also
      // undo the first material's issue, including its movement.
      await expectLater(startOrder, throwsStateError);
      expect(
        await (db.select(
          db.stockMovements,
        )..where((m) => m.referenceId.equals(draft.id))).get(),
        isEmpty,
      );
      await whRepo.transferBetweenWarehouses(
        merchantId: merchant.id,
        branchId: branch.id,
        fromWarehouseId: whWip.id,
        toWarehouseId: whRaw.id,
        productId: raw.id,
        quantity: const Quantity(500, scale: 1000),
      );
      await startOrder();
      final remainingRaw = await whRepo.getWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        productId: raw.id,
      );
      expect(remainingRaw.every((r) => r.currentQuantity.isZero), isTrue);
      await woRepo.returnMaterial(
        orderId: draft.id,
        merchantId: merchant.id,
        branchId: branch.id,
        materialProductId: raw.id,
        quantity: const Quantity(1000, scale: 1000), // -10 SAR
      );
      await woRepo.issueAdditionalMaterial(
        orderId: draft.id,
        merchantId: merchant.id,
        branchId: branch.id,
        materialProductId: raw.id,
        quantity: const Quantity(1000, scale: 1000), // +10 SAR
      );
      await woRepo.addCost(
        orderId: draft.id,
        merchantId: merchant.id,
        branchId: branch.id,
        costType: WorkOrderCostType.labor,
        description: 'عمالة تجميع',
        amount: const Money(3000, currency: Currency.sar), // 30 SAR
      );
      // Total = 2*20 (semi) + 6*10 (raw) + 30 (labor) = 130 SAR / 2 = 65 SAR/pc
      final completed = await woRepo.completeWorkOrder(
        orderId: draft.id,
        merchantId: merchant.id,
        branchId: branch.id,
        producedQuantity: const Quantity(2, scale: 1),
        scrapQuantity: const Quantity(0, scale: 1),
      );
      expect(completed.totalCost, const Money(13000, currency: Currency.sar));
      expect(completed.unitCost, const Money(6500, currency: Currency.sar));

      // Verify target warehouse received 2 pcs
      final whFinStock = (await whRepo.getWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whFin.id,
      )).single;
      expect(whFinStock.currentQuantity, const Quantity(2, scale: 1));

      // 7. Sell 1 finished good @ 200 SAR -> COGS must be 65.00 SAR (6500 minor)
      final saleRepo = getIt<SaleRepository>();
      final now = DateTime.now().toUtc();
      final invNo = await saleRepo.generateNextInvoiceNumber(
        merchant.id,
        branch.id,
      );
      final saleId = await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'e2e-sale-1',
          merchantId: merchant.id,
          branchId: branch.id,
          invoiceNumber: invNo,
          customerId: customer.id,
          subtotal: const Money(20000, currency: Currency.sar),
          discountAmount: const Money(0, currency: Currency.sar),
          taxAmount: const Money(0, currency: Currency.sar),
          totalAmount: const Money(20000, currency: Currency.sar),
          paidAmount: const Money(20000, currency: Currency.sar),
          remainingAmount: const Money(0, currency: Currency.sar),
          customerBalanceCredit: const Money(0, currency: Currency.sar),
          priceRefundAmount: const Money(0, currency: Currency.sar),
          paymentStatus: PaymentStatus.paid,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          SaleItem(
            id: 'e2e-si-1',
            saleId: 'e2e-sale-1',
            productId: fin.id,
            productName: fin.name,
            unitId: piece.id,
            unitName: piece.name,
            quantity: const Quantity(1, scale: 1),
            unitPrice: const Money(20000, currency: Currency.sar),
            costPriceSnapshot: const Money(6500, currency: Currency.sar),
            discountAmount: const Money(0, currency: Currency.sar),
            totalPrice: const Money(20000, currency: Currency.sar),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'e2e-sp-1',
            merchantId: merchant.id,
            branchId: branch.id,
            saleId: 'e2e-sale-1',
            moneyAccountId: account.id,
            amount: const Money(20000, currency: Currency.sar),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );
      expect(saleId, 'e2e-sale-1');
      final afterSale = await whRepo.getWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whFin.id,
      );
      expect(afterSale.single.currentQuantity, const Quantity(1));

      // 8. Verify P&L + Manufacturing reports + CSV + Job Card PDF
      final reportRepo = getIt<ReportRepository>();
      final start = now.subtract(const Duration(days: 1));
      final end = now.add(const Duration(days: 1));
      final pl = await reportRepo.getProfitLossReport(
        merchantId: merchant.id,
        branchId: branch.id,
        startDate: start,
        endDate: end,
      );
      expect(pl.costOfGoodsSold.minorUnits, 6500);

      final mfgReport = await reportRepo.getManufacturingReport(
        merchantId: merchant.id,
        branchId: branch.id,
        startDate: start,
        endDate: end,
      );
      expect(mfgReport.completedOrdersCount, 1);
      final csv = CsvExportService().exportManufacturingReport(mfgReport);
      expect(csv.startsWith(CsvExportService.utf8Bom), isTrue);
      expect(csv, contains(completed.orderNumber));

      final pdfBytes = await const BusinessDocumentService()
          .buildWorkOrderJobCardPdf(
            order: completed,
            businessName: merchant.businessName,
            branchName: branch.name,
          );
      expect(latin1.decode(pdfBytes.sublist(0, 5)), '%PDF-');

      // 9. Backup / Restore round-trip preserves all manufacturing & warehouse tables
      final serializer = BackupSerializer(
        db,
        authorizer: getIt<StaffAccessAuthorizer>(),
      );
      final pkg = await serializer.serialize(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(pkg.data['warehouses']!.length, 3);
      expect(pkg.data['warehouseTransfers']!.length, 2);
      expect(pkg.data['billOfMaterials']!.length, 2);
      expect(pkg.data['productionOrders']!.length, 1);
      expect(pkg.data['productionOrderCosts']!.length, 1);

      // Clear manufacturing & warehouse rows before restore to verify true round-trip
      await db.delete(db.productionOrderCosts).go();
      await db.delete(db.productionOrderMaterials).go();
      await db.delete(db.productionOrders).go();
      await db.delete(db.bomItems).go();
      await db.delete(db.billOfMaterials).go();
      await db.delete(db.warehouseTransfers).go();
      await db.delete(db.warehouseStockLevels).go();
      await db.delete(db.warehouses).go();

      final deserializer = BackupDeserializer.forTesting(
        db,
        credentials: testStaffPinCredentials(db),
      );
      await deserializer.restore(pkg);

      expect((await db.select(db.warehouses).get()).length, 3);
      expect((await db.select(db.warehouseTransfers).get()).length, 2);
      expect((await db.select(db.billOfMaterials).get()).length, 2);
      expect((await db.select(db.bomItems).get()).length, 3);
      expect((await db.select(db.productionOrders).get()).length, 1);
      expect((await db.select(db.productionOrderMaterials).get()).length, 2);
      expect((await db.select(db.productionOrderCosts).get()).length, 1);
    },
  );

  test(
    'optional manufacturing activation works cleanly for a non-factory preset',
    () async {
      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.supermarket,
        ),
        deviceName: 'Market Optional Mfg',
        ownerPin: '7416',
        customPreset: BusinessPreset.supermarket,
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

      // Disabled by default -> MRP rejects
      await expectLater(
        () => getIt<MrpRepository>().calculateRequirements(
          merchantId: merchant.id,
          branchId: branch.id,
        ),
        throwsA(isA<StateError>()),
      );

      // Enable manufacturing & multi-warehouse optionally in settings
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
        BusinessPreset.supermarket,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final piece = (await productRepo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      )).first;

      final flour = await productRepo.saveProduct(
        Product(
          id: 'opt-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'دقيق',
          baseUnit: piece,
          defaultSellingPrice: const Money(0),
          purchaseCost: const Money(500),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
      );
      final bread = await productRepo.saveProduct(
        Product(
          id: 'opt-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخبوزات طازجة',
          baseUnit: piece,
          defaultSellingPrice: const Money(2000),
          purchaseCost: const Money(0),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      final bom = await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: 'opt-bom',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: bread.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة مخبوزات',
          standardOverhead: const Money(0),
          items: [
            BomItem(
              id: 'opt-bi',
              bomId: 'opt-bom',
              materialProductId: flour.id,
              unitId: piece.id,
              quantity: const Quantity(2, scale: 1),
            ),
          ],
        ),
      );
      final wo = await getIt<WorkOrderRepository>().createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: bread.id,
        outputUnitId: piece.id,
        plannedQuantity: const Quantity(3, scale: 1),
      );
      final plan = await getIt<MrpRepository>().calculateRequirements(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      expect(wo.orderNumber, 'WO-0001');
      expect(
        plan.shortageItems.single.netShortage,
        const Quantity(6, scale: 1),
      );
    },
  );

  testWidgets(
    'WorkOrderDetailScreen shows standard vs actual variance, expiry pill, and exports Job Card PDF',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'WO PDF UI',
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
      final piece = (await productRepo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      )).firstWhere((u) => u.scale == 1);

      final raw = await productRepo.saveProduct(
        Product(
          id: 'pdf-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'خامة قياسية',
          baseUnit: piece,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(1000, currency: Currency.sar),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
        initialStock: const Quantity(10, scale: 1),
        initialCost: const Money(1000, currency: Currency.sar),
      );
      final fin = await productRepo.saveProduct(
        Product(
          id: 'pdf-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'منتج نهائي',
          baseUnit: piece,
          defaultSellingPrice: const Money(5000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      // Standard cost = 2 * 10 + 5 = 25.00 SAR/pc
      final bom = await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: 'pdf-bom',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: fin.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة قياسية',
          standardOverhead: const Money(500, currency: Currency.sar),
          items: [
            BomItem(
              id: 'pdf-bi',
              bomId: 'pdf-bom',
              materialProductId: raw.id,
              unitId: piece.id,
              quantity: const Quantity(2, scale: 1),
            ),
          ],
        ),
      );

      final woRepo = getIt<WorkOrderRepository>();
      final order = await woRepo.createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: fin.id,
        outputUnitId: piece.id,
        plannedQuantity: const Quantity(1, scale: 1),
        batchCode: 'BATCH-PDF',
        expiryDate: DateTime(2027, 8, 15),
      );
      await woRepo.startAndIssueMaterials(
        orderId: order.id,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      // Actual cost = 20 + 10 = 30.00 SAR/pc => variance = +5.00 SAR
      await woRepo.addCost(
        orderId: order.id,
        merchantId: merchant.id,
        branchId: branch.id,
        costType: WorkOrderCostType.labor,
        description: 'أجور فعلية',
        amount: const Money(1000, currency: Currency.sar),
      );
      final done = await woRepo.completeWorkOrder(
        orderId: order.id,
        merchantId: merchant.id,
        branchId: branch.id,
        producedQuantity: const Quantity(1, scale: 1),
      );

      String? savedName;
      List<int>? savedBytes;
      await tester.pumpWidget(
        MaterialApp(
          home: WorkOrderDetailScreen(
            orderId: done.id,
            exportDestination: ExportDestination.forTesting(
              (name, mimeType, bytes) async {
                savedName = name;
                savedBytes = bytes;
                expect(mimeType, 'application/pdf');
                return ExportResult.saved;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('wo-expiry-pill')), findsOneWidget);
      expect(find.textContaining('2027-08-15'), findsOneWidget);
      expect(find.textContaining('25.00 ر.س'), findsOneWidget);
      expect(find.textContaining('+5.00 ر.س'), findsOneWidget);

      await tester.tap(find.byKey(const Key('wo-export-pdf-button')));
      await tester.pumpAndSettle();
      expect(savedName, 'work_order_WO-0001.pdf');
      expect(savedBytes, isNotNull);
      expect(latin1.decode(savedBytes!.sublist(0, 5)), '%PDF-');
    },
  );
}
