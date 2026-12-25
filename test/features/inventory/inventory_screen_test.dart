import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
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

    final merchant = await getIt<ActivationRepository>().getActiveMerchant();
    final branch = await getIt<ActivationRepository>().getActiveBranch();
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );

    await getIt<ProductRepository>().seedDefaultsIfEmpty(
      BusinessPreset.garmentSupplies,
      merchantId: merchant!.id,
      branchId: branch!.id,
    );

    final units = await getIt<ProductRepository>().getUnits(merchantId: merchant.id, branchId: branch.id);
    final spoolUnit = units.firstWhere((u) => u.name == 'بكرة');

    // Create a product with initial stock
    final product = Product(
      id: 'prod-thread-blue',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'خيط خياطة كحلي',
      baseUnit: spoolUnit,
      defaultSellingPrice: const Money(1500),
      purchaseCost: const Money(1000),
    );

    await getIt<ProductRepository>().saveProduct(product);

    // Record opening movement
    await getIt<InventoryRepository>().recordMovement(
      StockMovement(
        id: 'sm-init',
        merchantId: merchant.id,
        branchId: branch.id,
        productId: 'prod-thread-blue',
        movementType: StockMovementType.opening,
        quantity: Quantity.integer(80),
        costPrice: const Money(1000),
        notes: 'رصيد افتتاحي أولي',
        createdAt: DateTime.now(),
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Inventory Screen Widget Tests', () {
    testWidgets('renders inventory overview cards, balances tab and movement ledger', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /inventory
      final invNav = find.text('المخزون وسجل الحركات');
      expect(invNav, findsWidgets);

      await tester.ensureVisible(invNav.first);
      await tester.tap(invNav.first);
      await tester.pumpAndSettle();

      // Verify Header & KPI metrics
      expect(find.text('المخزون وسجل الحركات (Inventory Ledger)'), findsOneWidget);
      expect(find.text('إجمالي قيمة المخزون'), findsOneWidget);
      expect(find.text('800.00 ج.م'), findsOneWidget); // 80 * 10.00 = 800.00 EGP
      expect(find.text('1 صنف'), findsOneWidget);

      // Verify Tab 1: Balances
      expect(find.text('أرصدة الأصناف بالمخزن'), findsOneWidget);
      expect(find.text('الرصيد: 80'), findsOneWidget);
      expect(find.text('القيمة: 800.00 ج.م'), findsOneWidget);

      // Switch to Tab 2: Movements Ledger
      final movementsTab = find.text('سجل حركات المخزون');
      await tester.tap(movementsTab);
      await tester.pumpAndSettle();

      expect(find.text('رصيد افتتاحي'), findsOneWidget);
      expect(find.text('+80'), findsOneWidget);
      expect(find.text('السبب: رصيد افتتاحي أولي'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
