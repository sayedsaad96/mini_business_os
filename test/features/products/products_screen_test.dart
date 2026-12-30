import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    // Pre-activate device with Garment Supplies preset
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'كاشير المحل',
        ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );

    // Seed preset units and categories
    final merchant = await getIt<ActivationRepository>().getActiveMerchant();
    await getIt<ProductRepository>().seedDefaultsIfEmpty(
      BusinessPreset.garmentSupplies,
      merchantId: merchant!.id,
    );
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    await getIt<StaffAuthService>().switchActiveUser(
      userId: owner.id,
      pin: '7416',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Products Screen Widget Tests', () {
    testWidgets('shows empty state initially and can open ProductFormScreen', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Tap on "المنتجات والأصناف" card on MerchantHomeScreen
      final productsNav = find.text('المنتجات والأصناف');
      expect(productsNav, findsOneWidget);

      await tester.ensureVisible(productsNav);
      await tester.tap(productsNav);
      await tester.pumpAndSettle();

      // Should now be on /products
      expect(find.text('المنتجات والأصناف'), findsOneWidget);
      expect(find.text('لا توجد أصناف مسجلة حتى الآن'), findsOneWidget);

      // Tap FloatingActionButton "+ إضافة صنف جديد"
      final addBtn = find.text('إضافة صنف جديد');
      expect(addBtn, findsOneWidget);

      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Should now be on /products/new
      expect(find.text('إضافة صنف جديد'), findsWidgets);
      expect(find.text('1. البيانات الأساسية للصنف'), findsOneWidget);
      expect(find.text('2. التسعير والتكلفة (ج.م)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('can create a new product and see it in products list', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /products
      final productsNav = find.text('المنتجات والأصناف');
      await tester.ensureVisible(productsNav);
      await tester.tap(productsNav);
      await tester.pumpAndSettle();

      // Open new product form
      final addBtn = find.text('إضافة صنف جديد');
      await tester.ensureVisible(addBtn);
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Fill Name
      final nameField = find.widgetWithText(TextFormField, 'اسم الصنف (مطلوب) *');
      await tester.enterText(nameField, 'خيط أبيض 40/2 تركي');

      // Fill Selling Price
      final sellPriceField = find.widgetWithText(TextFormField, 'سعر البيع الافتراضي *');
      await tester.enterText(sellPriceField, '15.00');

      // Fill Cost Price
      final costPriceField = find.widgetWithText(TextFormField, 'سعر التكلفة والشراء *');
      await tester.enterText(costPriceField, '10.00');

      // Scroll and Tap Save
      final saveBtn = find.text('حفظ الصنف والبيانات');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Should be back on /products showing newly created product
      expect(find.text('خيط أبيض 40/2 تركي'), findsOneWidget);
      expect(find.text('15.00 ج.م'), findsOneWidget);
      expect(find.text('التكلفة: 10.00 ج.م'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets(
      'navigates to CatalogSetupScreen and adds, edits, and deletes custom category and fractional unit',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final productsNav = find.text('المنتجات والأصناف');
        await tester.ensureVisible(productsNav);
        await tester.tap(productsNav);
        await tester.pumpAndSettle();

        // Open Catalog Setup Screen
        await tester.tap(find.byKey(const Key('products-catalog-setup-button')));
        await tester.pumpAndSettle();
        expect(find.text('التصنيفات والوحدات'), findsOneWidget);

        // Add custom category
        await tester.tap(find.byKey(const Key('catalog-setup-add-fab')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('category-name-field')),
          'أدوات سباكة',
        );
        await tester.enterText(
          find.byKey(const Key('category-desc-field')),
          'مواسير ومحابس',
        );
        await tester.tap(find.byKey(const Key('category-save-button')));
        await tester.pumpAndSettle();
        expect(find.text('أدوات سباكة'), findsOneWidget);
        expect(find.text('مواسير ومحابس'), findsOneWidget);

        final cats = await db.select(db.categories).get();
        final plumbingCat = cats.singleWhere((c) => c.name == 'أدوات سباكة');

        // Edit custom category
        await tester.ensureVisible(
          find.byKey(ValueKey('edit-category-${plumbingCat.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey('edit-category-${plumbingCat.id}')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('category-name-field')),
          'سباكة وصحي',
        );
        await tester.tap(find.byKey(const Key('category-save-button')));
        await tester.pumpAndSettle();
        expect(find.text('سباكة وصحي'), findsOneWidget);
        expect(find.text('أدوات سباكة'), findsNothing);

        // Delete custom category
        await tester.ensureVisible(
          find.byKey(ValueKey('delete-category-${plumbingCat.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey('delete-category-${plumbingCat.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm-delete-category-button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('سباكة وصحي'), findsNothing);

        // Switch to Units tab
        await tester.tap(find.byKey(const Key('catalog-tab-units')));
        await tester.pumpAndSettle();

        // Add custom fractional unit
        await tester.tap(find.byKey(const Key('catalog-setup-add-fab')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('unit-name-field')),
          'ماسورة',
        );
        await tester.enterText(
          find.byKey(const Key('unit-symbol-field')),
          'مس',
        );
        await tester.tap(find.byKey(const Key('unit-scale-fractional')));
        await tester.tap(find.byKey(const Key('unit-save-button')));
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byType(Scaffold).last),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(Scrollable).last,
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
        expect(find.text('ماسورة'), findsOneWidget);

        final units = await db.select(db.units).get();
        final pipeUnit = units.singleWhere((u) => u.name == 'ماسورة');
        expect(pipeUnit.scale, 1000);

        // Edit custom unit
        await tester.ensureVisible(
          find.byKey(ValueKey('edit-unit-${pipeUnit.id}')),
        );
        await tester.tap(find.byKey(ValueKey('edit-unit-${pipeUnit.id}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('unit-name-field')),
          'ماسورة 4م',
        );
        await tester.tap(find.byKey(const Key('unit-save-button')));
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byType(Scaffold).last),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(Scrollable).last,
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
        expect(find.text('ماسورة 4م'), findsOneWidget);

        // Delete custom unit
        await tester.ensureVisible(
          find.byKey(ValueKey('delete-unit-${pipeUnit.id}')),
        );
        await tester.tap(find.byKey(ValueKey('delete-unit-${pipeUnit.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm-delete-unit-button')));
        await tester.pumpAndSettle();
        expect(find.text('ماسورة 4م'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'quick-adds custom category and fractional unit inside ProductFormScreen and saves product',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final productsNav = find.text('المنتجات والأصناف');
        await tester.ensureVisible(productsNav);
        await tester.tap(productsNav);
        await tester.pumpAndSettle();

        await tester.tap(find.text('إضافة صنف جديد'));
        await tester.pumpAndSettle();

        // Quick-add custom category
        await tester.tap(find.byKey(const Key('product-quick-add-category')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('category-name-field')),
          'سباكة ومواسير',
        );
        await tester.tap(find.byKey(const Key('category-save-button')));
        await tester.pumpAndSettle();

        // Quick-add custom fractional unit
        await tester.tap(find.byKey(const Key('product-quick-add-unit')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('unit-name-field')),
          'متر طولي',
        );
        await tester.enterText(
          find.byKey(const Key('unit-symbol-field')),
          'م.ط',
        );
        await tester.tap(find.byKey(const Key('unit-scale-fractional')));
        await tester.tap(find.byKey(const Key('unit-save-button')));
        await tester.pumpAndSettle();

        // Fill product fields and save
        await tester.enterText(
          find.widgetWithText(TextFormField, 'اسم الصنف (مطلوب) *'),
          'ماسورة PVC ضغط عالي',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر البيع الافتراضي *'),
          '45.00',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر التكلفة والشراء *'),
          '30.00',
        );

        final saveBtn = find.text('حفظ الصنف والبيانات');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Returned to products list with new product using quick-added category & unit
        expect(find.text('ماسورة PVC ضغط عالي'), findsOneWidget);
        expect(find.text('سباكة ومواسير'), findsWidgets);
        expect(find.text('الوحدة: متر طولي'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'creates a service without stock tracking and displays service and SKU pills',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final productsNav = find.text('المنتجات والأصناف');
        await tester.ensureVisible(productsNav);
        await tester.tap(productsNav);
        await tester.pumpAndSettle();

        await tester.tap(find.text('إضافة صنف جديد'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'اسم الصنف (مطلوب) *'),
          'خدمة تركيب سخان',
        );
        await tester.enterText(
          find.byKey(const Key('product-sku-field')),
          'SRV-HEAT',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر البيع الافتراضي *'),
          '250.00',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر التكلفة والشراء *'),
          '0.00',
        );

        // Opening stock section is visible before turning off trackStock
        expect(
          find.text('3. الرصيد الافتتاحي الأولي بالمخزن'),
          findsOneWidget,
        );

        final trackSwitch = find.byKey(const Key('product-track-stock-switch'));
        await tester.ensureVisible(trackSwitch);
        await tester.tap(trackSwitch);
        await tester.pumpAndSettle();

        // Opening stock section hides for services
        expect(find.text('3. الرصيد الافتتاحي الأولي بالمخزن'), findsNothing);

        final saveBtn = find.text('حفظ الصنف والبيانات');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.text('خدمة تركيب سخان'), findsOneWidget);
        expect(find.text('خدمة بدون مخزون'), findsOneWidget);
        expect(find.text('SKU: SRV-HEAT'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'creates product with 2 packaging units, edits it, archives it, and filters inactive products',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final productsNav = find.text('المنتجات والأصناف');
        await tester.ensureVisible(productsNav);
        await tester.tap(productsNav);
        await tester.pumpAndSettle();

        await tester.tap(find.text('إضافة صنف جديد'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'اسم الصنف (مطلوب) *'),
          'صنف متعدد العبوات',
        );
        await tester.enterText(
          find.byKey(const Key('product-sku-field')),
          'MP-01',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر البيع الافتراضي *'),
          '20.00',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'سعر التكلفة والشراء *'),
          '12.00',
        );

        // Add 2 packaging units
        final addPackBtn = find.byKey(const Key('product-add-packaging-button'));
        await tester.ensureVisible(addPackBtn);
        await tester.tap(addPackBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('pack-factor-field-0')),
          '10',
        );

        await tester.ensureVisible(addPackBtn);
        await tester.tap(addPackBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('pack-factor-field-1')),
          '50',
        );

        final saveBtn = find.text('حفظ الصنف والبيانات');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.text('صنف متعدد العبوات'), findsOneWidget);
        expect(find.text('SKU: MP-01'), findsOneWidget);

        final saved = (await db.select(db.products).get()).singleWhere(
          (p) => p.name == 'صنف متعدد العبوات',
        );
        final savedPacks = await (db.select(
          db.productUnits,
        )..where((u) => u.productId.equals(saved.id))).get();
        expect(savedPacks.length, 2);

        // Clear transient SnackBar before tapping edit
        ScaffoldMessenger.of(
          tester.element(find.byType(Scaffold).last),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Open edit form via edit button
        await tester.tap(find.byKey(ValueKey('edit-product-${saved.id}')));
        await tester.pumpAndSettle();
        expect(find.text('تعديل الصنف'), findsOneWidget);

        // Edit name, SKU, remove second packaging unit, and deactivate
        await tester.enterText(
          find.widgetWithText(TextFormField, 'اسم الصنف (مطلوب) *'),
          'صنف معدل موقوف',
        );
        await tester.enterText(
          find.byKey(const Key('product-sku-field')),
          'MP-02',
        );

        final activeSwitch = find.byKey(const Key('product-active-switch'));
        await tester.ensureVisible(activeSwitch);
        await tester.tap(activeSwitch);
        await tester.pumpAndSettle();

        final removePack1 = find.byKey(const ValueKey('remove-packaging-1'));
        await tester.ensureVisible(removePack1);
        await tester.tap(removePack1);
        await tester.pumpAndSettle();

        final updateBtn = find.text('حفظ الصنف والبيانات');
        await tester.ensureVisible(updateBtn);
        await tester.tap(updateBtn);
        await tester.pumpAndSettle();

        expect(find.text('صنف معدل موقوف'), findsOneWidget);
        expect(find.text('SKU: MP-02'), findsOneWidget);
        expect(find.text('موقوف'), findsOneWidget);

        final packsAfter = await (db.select(
          db.productUnits,
        )..where((u) => u.productId.equals(saved.id))).get();
        expect(packsAfter.length, 1);

        // Filter inactive products
        final inactiveFilter = find.byKey(const Key('products-filter-inactive'));
        expect(inactiveFilter, findsOneWidget);
        await tester.tap(inactiveFilter);
        await tester.pumpAndSettle();
        expect(find.text('صنف معدل موقوف'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'displays active merchant currency symbol in ProductFormScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await db.update(db.merchants).write(
          const MerchantsCompanion(currency: Value('SAR')),
        );

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final productsNav = find.text('المنتجات والأصناف');
        await tester.ensureVisible(productsNav);
        await tester.tap(productsNav);
        await tester.pumpAndSettle();

        await tester.tap(find.text('إضافة صنف جديد'));
        await tester.pumpAndSettle();

        expect(find.text('2. التسعير والتكلفة (ر.س)'), findsOneWidget);
        expect(find.text('2. التسعير والتكلفة (بالجنيه المصري)'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
