import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Home immediately reconciles sales, collections, and low-stock alerts after returning from POS (B01)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1264, 900);
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: const Locale('en')),
    );
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-SUPERMARKET-2026',
      deviceName: 'QA Register',
      ownerPin: '7416',
    );
    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    await getIt<ShiftRepository>().openShift(
      merchantId: merchant.id,
      branchId: branch.id,
      openingCash: Money.zero(),
    );
    final unit = await getIt<ProductRepository>().createUnit(
      'Piece',
      'pc',
      merchantId: merchant.id,
    );
    await getIt<ProductRepository>().saveProduct(
      Product(
        id: 'prod-rice',
        merchantId: merchant.id,
        name: 'rice',
        barcode: '622000111',
        baseUnit: unit,
        defaultSellingPrice: const Money(900),
        purchaseCost: const Money(500),
      ),
      branchId: branch.id,
      initialStock: const Quantity(6),
    );

    final router = createAppRouter(initialLocation: '/home');
    addTearDown(router.dispose);
    await tester.pumpWidget(MiniBusinessOSApp(router: router));
    await tester.pumpAndSettle();

    expect(find.text('0.00 EGP'), findsNWidgets(4));
    // Match the numeric alert without matching the "Slow stock" shortcut.
    expect(find.textContaining(RegExp(r'\b\d+ low stock\b')), findsNothing);

    // Navigate from Home to POS and sell rice x2 for 18.00 EGP cash.
    final soldAction = find.text('Sold');
    await tester.ensureVisible(soldAction);
    await tester.tap(soldAction);
    await tester.pumpAndSettle();

    await tester.tap(find.text('rice').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('rice').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pay & Checkout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete Payment & Save Invoice'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Sale'));
    await tester.pumpAndSettle();

    // Return to Home with NO manual refresh and NO mode switch.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/home');
    expect(find.text('18.00 EGP'), findsNWidgets(2));
    expect(find.text('1 low stock'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
