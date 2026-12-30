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
import 'package:mini_business_os/features/manufacturing/presentation/screens/bom_list_screen.dart';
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
    'creates a SAR BOM with fractional material and overhead in BomFormScreen and displays/archives it in BomListScreen',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'Factory UI',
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

      await productRepo.saveProduct(
        Product(
          id: 'w-raw-kg',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'حبيبات بوليمر',
          baseUnit: kg,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(2000, currency: Currency.sar),
          itemType: ProductItemType.rawMaterial,
          isSellable: false,
        ),
        branchId: branch.id,
        initialStock: const Quantity(5000, scale: 1000),
        initialCost: const Money(2000, currency: Currency.sar),
      );
      await productRepo.saveProduct(
        Product(
          id: 'w-raw-box',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'كرتونة تعبئة',
          baseUnit: piece,
          defaultSellingPrice: const Money(0, currency: Currency.sar),
          purchaseCost: const Money(500, currency: Currency.sar),
          itemType: ProductItemType.packaging,
          isSellable: false,
        ),
        branchId: branch.id,
      );
      await productRepo.saveProduct(
        Product(
          id: 'w-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'جالون بلاستيك جاهز',
          baseUnit: piece,
          defaultSellingPrice: const Money(8000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
          itemType: ProductItemType.finishedGood,
          isSellable: true,
        ),
        branchId: branch.id,
      );

      await tester.pumpWidget(const MaterialApp(home: BomListScreen()));
      await tester.pumpAndSettle();

      // Open BomFormScreen via FAB
      await tester.tap(find.byKey(const Key('bom-add-fab')));
      await tester.pumpAndSettle();

      // Select output product
      await tester.tap(find.byKey(const Key('bom-output-product-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('جالون بلاستيك جاهز').last);
      await tester.pumpAndSettle();

      // Enter overhead 10.00 SAR
      await tester.enterText(
        find.byKey(const Key('bom-overhead-field')),
        '10',
      );
      await tester.pumpAndSettle();

      // Select material 0 (polymer 1.500 kg @ 20 SAR = 30 SAR)
      await tester.tap(find.byKey(const Key('bom-material-dropdown-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('حبيبات بوليمر').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('bom-material-qty-0')),
        '1.5',
      );
      await tester.pumpAndSettle();

      // Add material 1 (box 1 pc @ 5 SAR = 5 SAR)
      await tester.ensureVisible(
        find.byKey(const Key('bom-add-material-button')),
      );
      await tester.tap(find.byKey(const Key('bom-add-material-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bom-material-dropdown-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('كرتونة تعبئة').last);
      await tester.pumpAndSettle();

      // Live summary: 30 + 5 + 10 = 45.00 SAR
      expect(
        find.byKey(const Key('bom-cost-summary-card')),
        findsOneWidget,
      );
      expect(find.textContaining('45.00 ر.س'), findsWidgets);

      // Save BOM
      await tester.ensureVisible(find.byKey(const Key('bom-save-button')));
      await tester.tap(find.byKey(const Key('bom-save-button')));
      await tester.pumpAndSettle();

      // Back in BomListScreen
      expect(find.text('وصفة جالون بلاستيك جاهز'), findsOneWidget);
      expect(find.textContaining('45.00 ر.س'), findsOneWidget);
      expect(find.text('v1'), findsOneWidget);

      // Archive it
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold).last),
      ).clearSnackBars();
      await tester.pump();
      await tester.tap(find.byTooltip('أرشفة').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bom-archive-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('وصفة جالون بلاستيك جاهز'), findsNothing);

      // Visible again when Archived filter chip is enabled
      await tester.tap(find.byKey(const Key('bom-show-inactive-chip')));
      await tester.pumpAndSettle();
      expect(find.text('وصفة جالون بلاستيك جاهز'), findsOneWidget);
      expect(find.text('مؤرشفة'), findsOneWidget);
    },
  );
}
