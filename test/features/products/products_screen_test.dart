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
      expect(find.text('المنتجات والأصناف (Products)'), findsOneWidget);
      expect(find.text('لا توجد أصناف مسجلة حتى الآن'), findsOneWidget);

      // Tap FloatingActionButton "+ إضافة صنف جديد"
      final addBtn = find.text('إضافة صنف جديد');
      expect(addBtn, findsOneWidget);

      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Should now be on /products/new
      expect(find.text('إضافة صنف جديد'), findsWidgets);
      expect(find.text('1. البيانات الأساسية للصنف'), findsOneWidget);
      expect(find.text('2. التسعير والتكلفة (بالجنيه المصري)'), findsOneWidget);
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
  });
}
