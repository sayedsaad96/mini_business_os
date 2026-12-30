import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/production_repository.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/work_order.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late String merchant, branch, owner;
  late ProductionRepository repository;

  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    final activation = getIt<ActivationRepository>();
    await activation.activateDevice(
      activationCode: 'ACT-FACTORY-2026',
      deviceName: 'Factory',
      ownerPin: '7416',
    );
    merchant = (await activation.getActiveMerchant())!.id;
    branch = (await activation.getActiveBranch())!.id;
    owner = (await db.select(db.users).getSingle()).id;
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner,
        pin: '7416',
      ),
      isTrue,
    );
    final products = getIt<ProductRepository>();
    await products.seedDefaultsIfEmpty(
      BusinessPreset.factoryOperations,
      merchantId: merchant,
      branchId: branch,
    );
    final units = await products.getUnits(
      merchantId: merchant,
      branchId: branch,
    );

    Future<void> add(String id, String unit, int price, int count) async {
      final base = units.firstWhere((u) => u.name == unit);
      await products.saveProduct(
        Product(
          id: id,
          name: id,
          merchantId: merchant,
          branchId: branch,
          baseUnit: base,
          defaultSellingPrice: const Money(1000),
          purchaseCost: Money(price),
        ),
        branchId: branch,
        initialStock: Quantity(count * base.scale, scale: base.scale),
      );
    }

    await add('Resin', 'كيلو', 101, 4);
    await add('Box', 'قطعة', 10, 5);
    await add('Panel', 'قطعة', 80, 0);
    repository = getIt<ProductionRepository>();
  });
  tearDown(() => db.close());

  ProductionOrder order({
    String id = 'batch-1',
    String? scope,
    String? shop,
    String output = 'Panel',
    int amount = 3,
    int boxes = 2,
  }) => ProductionOrder(
    id: id,
    merchantId: shop ?? merchant,
    branchId: scope ?? branch,
    outputProductId: output,
    outputQuantity: Quantity(amount),
    materials: {
      'Resin': const Quantity(1250, scale: 1000),
      'Box': Quantity(boxes),
    },
  );

  Future<StockLevelEntry> balance(String id) => (db.select(
    db.stockLevels,
  )..where((s) => s.productId.equals(id))).getSingle();

  test('work orders conserve sub-minor costs on partial returns, cancellation and completion', () async {
    final repo = getIt<WorkOrderRepository>();
    final products = {
      for (final p in await db.select(db.products).get()) p.id: p,
    };
    Future<WorkOrder> startBatch() async {
      final draft = await repo.createWorkOrder(
        merchantId: merchant,
        branchId: branch,
        outputProductId: 'Panel',
        outputUnitId: products['Panel']!.baseUnitId,
        plannedQuantity: const Quantity(3),
        customMaterials: [
          WorkOrderMaterialDraft(
            materialProductId: 'Resin',
            unitId: products['Resin']!.baseUnitId,
            plannedQuantity: const Quantity(1250, scale: 1000),
          ),
        ],
      );
      return repo.startAndIssueMaterials(
        orderId: draft.id,
        merchantId: merchant,
        branchId: branch,
      );
    }

    final first = await startBatch();
    await repo.returnMaterial(
      orderId: first.id,
      merchantId: merchant,
      branchId: branch,
      materialProductId: 'Resin',
      quantity: const Quantity(500, scale: 1000),
    );
    expect((await balance('Resin')).inventoryValue, BigInt.from(32825));
    await repo.cancelWorkOrder(
      orderId: first.id,
      merchantId: merchant,
      branchId: branch,
      reason: 'Cancelled batch',
    );
    expect((await balance('Resin')).inventoryValue, BigInt.from(40400));
    final second = await startBatch();
    await repo.completeWorkOrder(
      orderId: second.id,
      merchantId: merchant,
      branchId: branch,
      producedQuantity: const Quantity(3),
    );
    expect((await balance('Panel')).inventoryValue, BigInt.from(12625));
    expect((await balance('Resin')).inventoryValue, BigInt.from(27775));
  });

  test('one atomic order preserves exact value, posts once and survives backup serialization', () async {
    final draft = order();
    final quote = await repository.preview(draft);
    expect(quote.totalCost, const Money(146));
    expect(quote.unitCost, const Money(49));
    expect((await balance('Resin')).currentQuantityValue, BigInt.from(4000));
    await repository.complete(draft, quote);
    await repository.complete(draft, quote);
    final panel = await balance('Panel');
    expect(panel.currentQuantityValue, BigInt.from(3));
    expect(panel.inventoryValue, BigInt.from(14625));
    expect(panel.averageCost, 49);
    expect((await balance('Box')).currentQuantityValue, BigInt.from(3));
    final resin = await balance('Resin');
    expect(resin.currentQuantityValue, BigInt.from(2750));
    expect(resin.inventoryValue, BigInt.from(27775));
    expect(resin.lastCost, 101);
    final movements = await (db.select(
      db.stockMovements,
    )..where((s) => s.referenceId.equals(draft.id))).get();
    expect(movements, hasLength(3));
    expect(movements.every((m) => m.createdByUserId == owner), isTrue);
    expect(
      movements.fold<BigInt>(
        BigInt.zero,
        (sum, m) => sum + m.inventoryValueDelta!,
      ),
      BigInt.zero,
    );
    final event = await (db.select(
      db.syncOutbox,
    )..where((s) => s.entityId.equals(draft.id))).getSingle();
    final effects = jsonDecode(event.payload)['effects'] as Map;
    expect(effects['stock_movements'], hasLength(3));
    expect(effects['stock_levels'], hasLength(3));
    expect(effects['production_order']['materials_value'], '14625');
    expect(
      await (db.select(
        db.auditLogs,
      )..where((a) => a.entityId.equals(draft.id))).get(),
      hasLength(1),
    );
    final backup = await getIt<BackupRepository>().createBackupPackage(
      merchantId: merchant,
      branchId: branch,
    );
    expect(
      backup.data['stockMovements']!.where((m) => m['referenceId'] == draft.id),
      hasLength(3),
    );
    expect(backup.verifyChecksum(), isTrue);
    await expectLater(
      repository.complete(order(amount: 4), quote),
      throwsStateError,
    );
  });

  test(
    'does not allow mixed scope, malformed orders or insufficient materials',
    () async {
      for (final invalid in [
        order(shop: 'another'),
        order(scope: 'another'),
        order(output: 'Box'),
        order(amount: 0),
        order(boxes: 0),
        order(boxes: 6),
      ]) {
        await expectLater(repository.preview(invalid), throwsStateError);
      }
      expect((await balance('Resin')).currentQuantityValue, BigInt.from(4000));
      expect(await db.select(db.postingReceipts).get(), isEmpty);
    },
  );

  test(
    'a locked product, unknown valuation or stale quote cannot move stock',
    () async {
      final draft = order();
      final quote = await repository.preview(draft);
      final counts = getIt<StockCountRepository>();
      final count = await counts.start(branchId: branch, productIds: {'Panel'});
      await expectLater(repository.complete(draft, quote), throwsStateError);
      await counts.cancel(count.id);
      await (db.update(
        db.stockLevels,
      )..where((r) => r.productId.equals('Box'))).write(
        StockLevelsCompanion(inventoryValue: Value(BigInt.from(5100))),
      );
      await expectLater(repository.complete(draft, quote), throwsStateError);
      await (db.update(db.stockLevels)..where((r) => r.productId.equals('Box')))
          .write(const StockLevelsCompanion(inventoryValue: Value(null)));
      await expectLater(repository.preview(draft), throwsStateError);
      expect((await balance('Resin')).currentQuantityValue, BigInt.from(4000));
      expect(await db.select(db.postingReceipts).get(), isEmpty);
    },
  );

  test(
    'posting rolls back all movements if the receipt cannot be saved',
    () async {
      final draft = order();
      final quote = await repository.preview(draft);
      await db.customStatement(
        """CREATE TEMP TRIGGER fail_receipt BEFORE INSERT ON stock_movements
      WHEN NEW.movement_type='production_receipt'
      BEGIN SELECT RAISE(ABORT,'simulated storage failure'); END""",
      );
      await expectLater(repository.complete(draft, quote), throwsA(anything));
      expect((await balance('Resin')).currentQuantityValue, BigInt.from(4000));
      expect((await balance('Box')).currentQuantityValue, BigInt.from(5));
      expect(await db.select(db.stockLevels).get(), hasLength(2));
      expect(await db.select(db.stockMovements).get(), hasLength(2));
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      await db.customStatement('DROP TRIGGER fail_receipt');
      await repository.complete(draft, quote);
      expect((await balance('Panel')).currentQuantityValue, BigInt.from(3));
    },
  );

  test(
    'a second batch uses the weighted average and rejects a changed session',
    () async {
      final first = order();
      await repository.complete(first, await repository.preview(first));
      final next = order(id: 'batch-2', amount: 2);
      final quote = await repository.preview(next);
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner,
        pin: '7416',
      );
      await expectLater(repository.complete(next, quote), throwsStateError);
      await repository.complete(next, await repository.preview(next));
      final output = await balance('Panel');
      expect(output.averageCost, 59);
      expect(output.lastCost, 73);
      expect(output.inventoryValue, BigInt.from(29250));
    },
  );

  test('regular traders cannot post production and stock damage uses the signed-in actor', () async {
    await db
        .update(db.merchants)
        .write(
          const MerchantsCompanion(businessPreset: Value('general_trade')),
        );
    await expectLater(repository.preview(order()), throwsStateError);
    await getIt<InventoryRepository>().recordDamage(
      branchId: branch,
      productId: 'Box',
      damagedQuantity: const Quantity(1),
      reason: 'damaged',
      userId: 'wrong-user',
    );
    final damage = await (db.select(
      db.stockMovements,
    )..where((r) => r.movementType.equals('damage'))).getSingle();
    expect(damage.createdByUserId, owner);
  });

  test(
    'the quote, output balance, movements and total use the factory currency',
    () async {
      await db
          .update(db.merchants)
          .write(const MerchantsCompanion(currency: Value('SAR')));
      final draft = order();
      final quote = await repository.preview(draft);
      expect(quote.totalCost.currency, Currency.sar);
      await repository.complete(draft, quote);
      final inventory = getIt<InventoryRepository>();
      expect(
        (await inventory.getStockLevel(
          branch,
          'Panel',
        ))!.totalValuation.currency,
        Currency.sar,
      );
      expect(
        (await inventory.getMovements(branch))
            .every((m) => m.costPrice.currency == Currency.sar),
        isTrue,
      );
      expect(
        await inventory.getTotalInventoryValuation(branch),
        const Money(454, currency: Currency.sar),
      );
      final now = DateTime.now();
      final report = await getIt<ReportRepository>().getOperationsReport(
        merchantId: merchant,
        branchId: branch,
        startDate: now.subtract(const Duration(days: 1)),
        endDate: now.add(const Duration(days: 1)),
      );
      final issues = report.stockMovements.where(
        (m) => m.movementType == 'production_issue',
      );
      expect(
        issues.map((m) => m.quantityLabel),
        unorderedEquals(['-1.25 كيلو', '-2 قطعة']),
      );
      expect(issues.first.arabicLabel, 'صرف خامات');
      final receipt = report.stockMovements.singleWhere(
        (m) => m.movementType == 'production_receipt',
      );
      expect(receipt.englishLabel, 'Production receipt');
      expect(receipt.totalValue, quote.totalCost);
      expect(report.totalShiftVariance.currency, Currency.sar);
      final csv = CsvExportService().exportOperationsReport(report);
      expect(csv, contains('-1.25 كيلو'));
      expect(csv, contains('3 قطعة'));
    },
  );

  test('cashiers cannot preview or post a factory order', () async {
    final draft = order();
    final quote = await repository.preview(draft);
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant,
      branchId: branch,
      name: 'Cashier',
      role: UserRole.cashier,
      pin: '8527',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: cashier.id,
        pin: '8527',
      ),
      isTrue,
    );
    await expectLater(repository.preview(draft), throwsStateError);
    await expectLater(repository.complete(draft, quote), throwsStateError);
    expect(await db.select(db.postingReceipts).get(), isEmpty);
  });

  test(
    'a production issue cannot silently bypass fabric roll allocation',
    () async {
      await db
          .into(db.commercialRecords)
          .insert(
            CommercialRecordsCompanion.insert(
              merchantId: merchant,
              branchId: branch,
              kind: 'fabric_profiles',
              id: 'Resin',
              payload: '{}',
              actorId: owner,
              revision: 1,
              updatedAt: DateTime.now(),
            ),
          );
      await expectLater(repository.preview(order()), throwsStateError);
    },
  );

  testWidgets(
    'inventory opens the order form, previews material cost and refreshes balances',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = createAppRouter(initialLocation: '/inventory');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();
      Finder field(String id) => find.byKey(ValueKey(id));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(field('inventory-production-order'));
      await tap(field('production-output-product'));
      await tap(find.text('Panel').last);
      await tester.enterText(field('production-output-quantity'), '٣');
      await tap(field('production-material-product-0'));
      await tap(find.text('Resin').last);
      await tester.enterText(field('production-material-quantity-0'), '١٫٢٥');
      await tap(field('production-add-material'));
      await tap(field('production-material-product-1'));
      await tap(find.text('Box').last);
      await tester.enterText(field('production-material-quantity-1'), '٢');
      await tap(field('production-preview'));
      await tap(find.text('ترحيل أمر الإنتاج'));
      await tap(field('production-confirm'));
      expect((await balance('Panel')).inventoryValue, BigInt.from(14625));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Panel'),
        140,
        scrollable: find
            .descendant(
              of: field('inventory-balances'),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 5,
      );
      await tester.pumpAndSettle();
      expect(find.text('Panel'), findsOneWidget);
      await tap(find.text('سجل حركات المخزون'));
      expect(find.text('استلام إنتاج'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
