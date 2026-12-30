import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_orders_list_screen.dart';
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

  testWidgets(
    'creates, starts, adds labor cost, and completes a SAR work order from BOM through the UI',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'WO UI',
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
      final units = await productRepo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final piece = units.firstWhere((u) => u.scale == 1);
      final kg = units.firstWhere((u) => u.scale == 1000);

      final raw = await productRepo.saveProduct(
        Product(
          id: 'u-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'قماش قطن خام',
          baseUnit: kg,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(3000, currency: Currency.sar),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
        initialStock: const Quantity(20000, scale: 1000),
        initialCost: const Money(3000, currency: Currency.sar),
      );
      final fin = await productRepo.saveProduct(
        Product(
          id: 'u-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'تيشيرت جاهز',
          baseUnit: piece,
          defaultSellingPrice: const Money(12000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: 'u-bom',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: fin.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة تيشيرت',
          standardOverhead: const Money(0, currency: Currency.sar),
          items: [
            BomItem(
              id: 'u-bi',
              bomId: 'u-bom',
              materialProductId: raw.id,
              unitId: kg.id,
              quantity: const Quantity(1000, scale: 1000), // 1 kg @ 30 SAR
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(home: WorkOrdersListScreen()),
      );
      await tester.pumpAndSettle();

      // Open WorkOrderFormScreen
      await tester.tap(find.byKey(const Key('wo-add-fab')));
      await tester.pumpAndSettle();

      // Set planned quantity = 2
      await tester.enterText(
        find.byKey(const Key('wo-planned-qty-field')),
        '2',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('wo-create-button')));
      await tester.tap(find.byKey(const Key('wo-create-button')));
      await tester.pumpAndSettle();

      // Now automatically opened WorkOrderDetailScreen for WO-0001
      expect(find.text('WO-0001'), findsOneWidget);
      expect(find.text('مسودة'), findsOneWidget);

      // Start & Issue materials (2 kg * 30 = 60.00 SAR)
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold).last),
      ).clearSnackBars();
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('wo-start-issue-button')),
      );
      await tester.tap(find.byKey(const Key('wo-start-issue-button')));
      await tester.pumpAndSettle();
      expect(find.text('قيد التشغيل'), findsOneWidget);
      expect(find.textContaining('60.00 ر.س'), findsWidgets);

      // Add Direct Labor cost = 20.00 SAR -> total 80.00 SAR
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold).last),
      ).clearSnackBars();
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('wo-add-cost-button')));
      await tester.tap(find.byKey(const Key('wo-add-cost-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('wo-cost-desc-field')),
        'أجر خياطة',
      );
      await tester.enterText(
        find.byKey(const Key('wo-cost-amount-field')),
        '20',
      );
      await tester.tap(find.byKey(const Key('wo-cost-save-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('80.00 ر.س'), findsWidgets);

      // Complete order: 2 good pcs -> unit cost = 40.00 SAR
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold).last),
      ).clearSnackBars();
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('wo-complete-button')));
      await tester.tap(find.byKey(const Key('wo-complete-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wo-complete-confirm-button')));
      await tester.pumpAndSettle();

      expect(find.text('مكتمل'), findsOneWidget);
      expect(find.textContaining('40.00 ر.س'), findsOneWidget);
    },
  );
}
