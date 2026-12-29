import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({AppDatabase db, Merchant merchant, Branch branch})> bootEnglishApp(
    WidgetTester tester,
  ) async {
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
      initialStock: const Quantity(4),
    );
    return (db: db, merchant: merchant, branch: branch);
  }

  group('Purchase workflows regression (B02, B03, B04)', () {
    testWidgets('newly created supplier is immediately selectable while preserving draft items (B02)', (tester) async {
      await bootEnglishApp(tester);
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      final buyAction = find.text('Bought');
      await tester.ensureVisible(buyAction);
      await tester.tap(buyAction);
      await tester.pumpAndSettle();

      // Add a draft item before creating a supplier.
      await tester.tap(find.text('Add Item'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Invoice Items (1)'), findsOneWidget);

      // Create new supplier "qa" from inside purchase form.
      await tester.tap(find.text('New Supplier'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'qa');
      await tester.ensureVisible(find.text('Save Supplier'));
      await tester.tap(find.text('Save Supplier'));
      await tester.pumpAndSettle();

      // Draft item is preserved and "qa" is immediately selected.
      expect(find.text('Invoice Items (1)'), findsOneWidget);
      final dropdown = tester.widget<DropdownButtonFormField<Supplier>>(
        find.byType(DropdownButtonFormField<Supplier>),
      );
      expect(dropdown.initialValue?.name, 'qa');
      expect(find.textContaining('qa (Balance:'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('purchase save preserves Home ancestor and supports Back, Escape, and Alt+Left (B03)', (tester) async {
      final env = await bootEnglishApp(tester);
      await getIt<PartyRepository>().saveSupplier(
        Supplier(
          id: 'supp-qa',
          merchantId: env.merchant.id,
          branchId: env.branch.id,
          name: 'qa',
        ),
      );
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      Future<void> createPurchaseFromHome() async {
        final buyAction = find.text('Bought');
        await tester.ensureVisible(buyAction);
        await tester.tap(buyAction);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<Supplier>));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('qa (Balance:').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add Item'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Add'));
        await tester.pumpAndSettle();

        final credit = find.text('Credit');
        await tester.ensureVisible(credit);
        await tester.tap(credit);
        await tester.pumpAndSettle();

        final saveBtn = find.text('Save & Receive Invoice');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
      }

      // 1. Return via Back button
      await createPurchaseFromHome();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      expect(find.text('Purchase Invoices & Supplies'), findsOneWidget);
      expect(router.canPop(), isTrue);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/home',
      );

      // 2. Return via Escape
      await createPurchaseFromHome();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/home',
      );

      // 3. Return via Alt+Left
      await createPurchaseFromHome();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/home',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('opening /purchases directly as root provides Home button to reach /home (B03)', (tester) async {
      await bootEnglishApp(tester);
      final router = createAppRouter(initialLocation: '/purchases');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      final homeBtn = find.byKey(const Key('purchases-return-home-button'));
      expect(homeBtn, findsOneWidget);
      await tester.tap(homeBtn);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/home');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('purchase detail and list immediately show zero due after full supplier return (B04)', (tester) async {
      final env = await bootEnglishApp(tester);
      await getIt<PartyRepository>().saveSupplier(
        Supplier(
          id: 'supp-qa',
          merchantId: env.merchant.id,
          branchId: env.branch.id,
          name: 'qa',
        ),
      );
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      // Create an unpaid credit purchase of 5.00 EGP (rice x1 at cost 5.00).
      final buyAction = find.text('Bought');
      await tester.ensureVisible(buyAction);
      await tester.tap(buyAction);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<Supplier>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('qa (Balance:').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Item'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Credit'));
      await tester.tap(find.text('Credit'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save & Receive Invoice'));
      await tester.tap(find.text('Save & Receive Invoice'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Due: 5.00 EGP'), findsOneWidget);

      // Open detail screen.
      await tester.tap(find.text('qa').first);
      await tester.pumpAndSettle();
      expect(find.text('5.00 EGP'), findsWidgets);

      // Return full quantity against supplier balance.
      final returnBtn = find.text('Return to Supplier');
      await tester.ensureVisible(returnBtn);
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();

      final deductOption = find.text('Deduct from Supplier Payable Balance');
      await tester.ensureVisible(deductOption);
      await tester.tap(deductOption);
      await tester.pumpAndSettle();

      final confirmReturn = find.text('Confirm & Save Return');
      await tester.ensureVisible(confirmReturn);
      ScaffoldMessenger.of(tester.element(confirmReturn)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(confirmReturn);
      await tester.pumpAndSettle();

      // Back on detail screen: due must immediately be 0.00 EGP without manual refresh.
      expect(find.text('Purchase Invoice Details'), findsOneWidget);
      final purchaseRow = await env.db.select(env.db.purchases).getSingle();
      final netPurchase = await getIt<PurchaseRepository>().getPurchaseById(
        purchaseRow.id,
      );
      expect(netPurchase?.remainingAmount, Money.zero());
      final dueLabel = find.text('Remaining (Supplier Due):');
      expect(dueLabel, findsOneWidget);
      final dueRow = find.ancestor(of: dueLabel, matching: find.byType(Row));
      expect(
        find.descendant(of: dueRow, matching: find.text('0.00 EGP')),
        findsOneWidget,
      );

      // Back on purchases list: due and Supplier Dues KPI must immediately be 0.00 EGP.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      expect(find.textContaining('Due: 5.00 EGP'), findsNothing);
      expect(find.text('0.00 EGP'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
