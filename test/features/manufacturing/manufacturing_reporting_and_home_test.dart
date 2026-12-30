import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/screens/merchant_home_screen.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/files/export_destination.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/work_order.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_manufacturing_card.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/presentation/screens/reports_dashboard_screen.dart';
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

  Future<({String merchantId, String branchId, WorkOrder done, WorkOrder wip})>
  seedFactoryWithOrders() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: ActivationPayload.demoCodeFor(
        BusinessPreset.factoryOperations,
      ),
      deviceName: 'Phase5 Station',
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
        id: 'p5-raw',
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
      initialStock: const Quantity(10000, scale: 1000), // 10 kg @ 20 SAR
      initialCost: const Money(2000, currency: Currency.sar),
    );
    final fin = await productRepo.saveProduct(
      Product(
        id: 'p5-fin',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'باب ألومنيوم',
        baseUnit: piece,
        defaultSellingPrice: const Money(30000, currency: Currency.sar),
        purchaseCost: const Money(0, currency: Currency.sar),
        itemType: ProductItemType.finishedGood,
        isSellable: true,
      ),
      branchId: branch.id,
    );

    final bom = await getIt<BomRepository>().saveBom(
      BillOfMaterial(
        id: 'p5-bom',
        merchantId: merchant.id,
        branchId: branch.id,
        outputProductId: fin.id,
        outputUnitId: piece.id,
        outputQuantity: const Quantity(1, scale: 1),
        name: 'وصفة باب ألومنيوم',
        standardOverhead: const Money(0, currency: Currency.sar),
        items: [
          BomItem(
            id: 'p5-bi',
            bomId: 'p5-bom',
            materialProductId: raw.id,
            unitId: kg.id,
            quantity: const Quantity(2000, scale: 1000), // 2 kg/pc
          ),
        ],
      ),
    );

    final woRepo = getIt<WorkOrderRepository>();
    // Order 1: Completed (2 pcs planned -> 4 kg = 80 SAR + 40 SAR labor = 120 SAR; 3 good + 1 scrap => 75% yield)
    final o1 = await woRepo.createWorkOrder(
      merchantId: merchant.id,
      branchId: branch.id,
      bomId: bom.id,
      outputProductId: fin.id,
      outputUnitId: piece.id,
      plannedQuantity: const Quantity(2, scale: 1),
    );
    await woRepo.startAndIssueMaterials(
      orderId: o1.id,
      merchantId: merchant.id,
      branchId: branch.id,
    );
    await woRepo.addCost(
      orderId: o1.id,
      merchantId: merchant.id,
      branchId: branch.id,
      costType: WorkOrderCostType.labor,
      description: 'أجور تصنيع',
      amount: const Money(4000, currency: Currency.sar),
    );
    final done = await woRepo.completeWorkOrder(
      orderId: o1.id,
      merchantId: merchant.id,
      branchId: branch.id,
      producedQuantity: const Quantity(3, scale: 1),
      scrapQuantity: const Quantity(1, scale: 1),
    );

    // Order 2: In-progress WIP (1 pc -> 2 kg = 40 SAR + 10 SAR utilities = 50 SAR WIP)
    final o2 = await woRepo.createWorkOrder(
      merchantId: merchant.id,
      branchId: branch.id,
      bomId: bom.id,
      outputProductId: fin.id,
      outputUnitId: piece.id,
      plannedQuantity: const Quantity(1, scale: 1),
    );
    await woRepo.startAndIssueMaterials(
      orderId: o2.id,
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final wip = await woRepo.addCost(
      orderId: o2.id,
      merchantId: merchant.id,
      branchId: branch.id,
      costType: WorkOrderCostType.utilities,
      description: 'كهرباء',
      amount: const Money(1000, currency: Currency.sar),
    );

    // Draft order needing 5 pcs (10 kg) vs 4 kg left => 6 kg shortage in MRP
    await woRepo.createWorkOrder(
      merchantId: merchant.id,
      branchId: branch.id,
      bomId: bom.id,
      outputProductId: fin.id,
      outputUnitId: piece.id,
      plannedQuantity: const Quantity(5, scale: 1),
    );

    return (
      merchantId: merchant.id,
      branchId: branch.id,
      done: done,
      wip: wip,
    );
  }

  test(
    'computes accurate manufacturing report metrics and exports BOM-prefixed CSV',
    () async {
      final f = await seedFactoryWithOrders();
      final now = DateTime.now().toUtc();
      final start = now.subtract(const Duration(days: 1));
      final end = now.add(const Duration(days: 1));

      final report = await getIt<ReportRepository>().getManufacturingReport(
        merchantId: f.merchantId,
        branchId: f.branchId,
        startDate: start,
        endDate: end,
      );

      expect(report.currency, Currency.sar);
      expect(report.totalOrdersCount, 3);
      expect(report.completedOrdersCount, 1);
      expect(report.inProgressOrdersCount, 1);
      expect(report.draftOrdersCount, 1);
      expect(report.totalMaterialCost, const Money(12000, currency: Currency.sar));
      expect(report.totalOverheadCost, const Money(5000, currency: Currency.sar));
      expect(report.totalProductionCost, const Money(17000, currency: Currency.sar));
      expect(report.wipInventoryValue, const Money(5000, currency: Currency.sar));
      expect(report.ordersWithScrapCount, 1);
      expect(report.overallYieldPercent, closeTo(75.0, 0.01));
      expect(report.topMaterialsConsumed.single.netConsumedQuantity, const Quantity(6000, scale: 1000));
      expect(report.overheadBreakdown.length, 2);

      for (final filter in const [
        ReportFilter(productId: 'unrelated-product'),
        ReportFilter(categoryId: 'unrelated-category'),
        ReportFilter(staffId: 'unrelated-employee'),
      ]) {
        final filtered = await getIt<ReportRepository>().getManufacturingReport(
          merchantId: f.merchantId,
          branchId: f.branchId,
          startDate: start,
          endDate: end,
          filter: filter,
        );
        expect(filtered.totalOrdersCount, 0);
        expect(filtered.wipInventoryValue, const Money(0, currency: Currency.sar));
      }

      final csv = CsvExportService().exportManufacturingReport(report);
      expect(csv.startsWith(CsvExportService.utf8Bom), isTrue);
      expect(csv, contains(f.done.orderNumber));
      expect(csv, contains(f.wip.orderNumber));
      expect(csv, contains('170.00'));
    },
  );

  testWidgets(
    'ReportsDashboardScreen shows Manufacturing tab and exports CSV for factory merchant',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final f = await seedFactoryWithOrders();
      String? exportedName;

      await tester.pumpWidget(
        MaterialApp(
          home: ReportsDashboardScreen(
            exportDestination: ExportDestination.forTesting(
              (name, mimeType, bytes) async {
                exportedName = name;
                expect(bytes, isNotEmpty);
                return ExportResult.saved;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('التصنيع والإنتاج'), findsOneWidget);
      await tester.ensureVisible(find.text('التصنيع والإنتاج'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('التصنيع والإنتاج'));
      await tester.pumpAndSettle();

      expect(find.textContaining('170.00 ر.س'), findsWidgets);
      expect(find.textContaining('50.00 ر.س'), findsWidgets);
      expect(find.textContaining(f.done.orderNumber), findsWidgets);

      await tester.tap(find.byKey(const Key('reports-export-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تصدير CSV'));
      await tester.pumpAndSettle();
      expect(exportedName, 'report_manufacturing.csv');
    },
  );

  testWidgets(
    'Home and Owner manufacturing pulse cards display WIP, costs, and shortage alerts',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final f = await seedFactoryWithOrders();

      await tester.pumpWidget(const MaterialApp(home: MerchantHomeScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home-manufacturing-strip')), findsOneWidget);
      expect(find.textContaining('قيد التشغيل: 1'), findsOneWidget);
      expect(find.textContaining('عجز خامات: 1'), findsOneWidget);
      expect(find.text('أوامر التشغيل'), findsWidgets);
      expect(find.text('الوصفات (BOM)'), findsWidgets);
      expect(find.text('تخطيط الخامات (MRP)'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OwnerManufacturingCard(
              merchantId: f.merchantId,
              branchId: f.branchId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('owner-manufacturing-pulse-card')),
        findsOneWidget,
      );
      expect(find.textContaining('50.00 ر.س'), findsOneWidget);
      expect(find.textContaining('170.00 ر.س'), findsOneWidget);
      expect(find.textContaining('عجز خامات (MRP): 1'), findsOneWidget);
    },
  );
}
