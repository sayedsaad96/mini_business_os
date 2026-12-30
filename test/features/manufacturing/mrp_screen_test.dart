import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/mrp_planner_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_prefill.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_cubit.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_state.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchase_form_screen.dart';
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
    'displays shortages, simulates target demand, and opens prefilled purchase form',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'MRP UI',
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
          id: 'ui-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'حبيبات بلاستيك',
          baseUnit: kg,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(1000, currency: Currency.sar),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
      );
      final fin = await productRepo.saveProduct(
        Product(
          id: 'ui-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'عبوة بلاستيكية',
          baseUnit: piece,
          defaultSellingPrice: const Money(5000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      final partyRepo = getIt<PartyRepository>();
      await partyRepo.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
      final supplier = Supplier(
        id: 'ui-sup',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مورد البلاستيك',
        currentBalance: const Money(0, currency: Currency.sar),
      );
      await partyRepo.saveSupplier(supplier, branchId: branch.id);
      final seedPurchase = getIt<PurchaseFormCubit>();
      await seedPurchase.init(merchantId: merchant.id, branchId: branch.id);
      seedPurchase.setSupplier(supplier);
      seedPurchase.setPaymentMode(PurchasePaymentMode.credit);
      seedPurchase.addItem(
        raw,
        unit: kg,
        quantity: const Quantity(1000, scale: 1000), // 1 kg @ 10 SAR
        customCost: const Money(1000, currency: Currency.sar),
      );
      await seedPurchase.submitPurchase(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      await seedPurchase.close();

      final bom = await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: 'ui-bom',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: fin.id,
          outputUnitId: piece.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة عبوة',
          standardOverhead: const Money(0, currency: Currency.sar),
          items: [
            BomItem(
              id: 'ui-bi',
              bomId: 'ui-bom',
              materialProductId: raw.id,
              unitId: kg.id,
              quantity: const Quantity(2000, scale: 1000), // 2 kg/pc
            ),
          ],
        ),
      );

      await getIt<WorkOrderRepository>().createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: fin.id,
        outputUnitId: piece.id,
        plannedQuantity: const Quantity(2, scale: 1), // needs 4 kg; 1 kg avail => 3 kg short (30 SAR)
      );

      final router = GoRouter(
        initialLocation: '/manufacturing/mrp',
        routes: [
          GoRoute(
            path: '/manufacturing/mrp',
            builder: (_, _) => const MrpPlannerScreen(),
          ),
          GoRoute(
            path: '/purchases/new',
            builder: (_, state) => PurchaseFormScreen(
              prefill: state.extra is PurchasePrefillRequest
                  ? state.extra as PurchasePrefillRequest
                  : null,
            ),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      // Verify initial shortage card & order reference & SAR cost
      expect(find.byKey(Key('mrp-item-${raw.id}')), findsOneWidget);
      expect(find.textContaining('WO-0001'), findsOneWidget);
      expect(find.textContaining('30.00 ر.س'), findsWidgets);

      // Simulate 1 more unit (+2 kg => 6 kg required, 5 kg shortage => 50.00 SAR)
      await tester.enterText(
        find.byKey(const Key('mrp-sim-qty-field')),
        '1',
      );
      await tester.tap(find.byKey(const Key('mrp-add-target-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('50.00 ر.س'), findsWidgets);

      // Select shortage & create purchase invoice
      await tester.tap(find.byKey(Key('mrp-select-${raw.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mrp-create-purchase-button')));
      await tester.pumpAndSettle();

      // Verify PurchaseFormScreen opened pre-populated with material & supplier
      expect(find.text('حبيبات بلاستيك'), findsOneWidget);
      expect(find.textContaining('مورد البلاستيك'), findsWidgets);
    },
  );
}
