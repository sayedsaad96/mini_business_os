import 'dart:async';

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
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/screens/dialogs/money_transfer_dialog.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/debts_aging_report.dart';
import 'package:mini_business_os/features/reports/domain/models/inventory_valuation_report.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

class _DelayedReports implements ReportRepository {
  final daily = Completer<DailyClosingSummary>();
  final inventory = Completer<InventoryValuationReport>();
  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
    ReportFilter? filter,
  }) => daily.future;
  @override
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) => inventory.future;
  @override
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async => DebtsAgingReport.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({AppDatabase db, Merchant merchant, Branch branch})> boot(
    WidgetTester tester, {
    Size size = const Size(1264, 900),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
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
      deviceName: 'QA',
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
    return (db: db, merchant: merchant, branch: branch);
  }

  group('Medium & Low workflow regressions (B07, B08, B09, B13, B14, B17)', () {
    testWidgets('opening cash rejects blank/malformed input and accepts explicit 0 (B07)', (tester) async {
      final env = await boot(tester);
      final router = createAppRouter(initialLocation: '/shifts');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Shift (Open Drawer)'));
      await tester.pumpAndSettle();
      expect(await env.db.select(env.db.cashShifts).get(), isEmpty);
      expect(find.textContaining('enter opening cash'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '12.3.4');
      await tester.tap(find.text('Start New Shift (Open Drawer)'));
      await tester.pumpAndSettle();
      expect(await env.db.select(env.db.cashShifts).get(), isEmpty);

      await tester.enterText(find.byType(TextField).first, '0');
      await tester.tap(find.text('Start New Shift (Open Drawer)'));
      await tester.pumpAndSettle();
      final shift = await env.db.select(env.db.cashShifts).getSingle();
      expect(shift.openingCash, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('POS split checkout displays inline unmet balance error inside dialog (B08)', (tester) async {
      final env = await boot(tester);
      await getIt<ShiftRepository>().openShift(
        merchantId: env.merchant.id,
        branchId: env.branch.id,
        openingCash: Money.zero(),
      );
      final unit = await getIt<ProductRepository>().createUnit(
        'Piece',
        'pc',
        merchantId: env.merchant.id,
      );
      await getIt<ProductRepository>().saveProduct(
        Product(
          id: 'prod-rice',
          merchantId: env.merchant.id,
          name: 'rice',
          baseUnit: unit,
          defaultSellingPrice: const Money(900),
          purchaseCost: const Money(500),
        ),
        branchId: env.branch.id,
        initialStock: const Quantity(4),
      );
      final router = createAppRouter(initialLocation: '/pos');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('rice').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('rice').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay & Checkout'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Split Pay'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Confirm Split Payment'));
      await tester.tap(find.text('Confirm Split Payment'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('checkout-inline-error')), findsOneWidget);
      expect(find.textContaining('18.00 EGP'), findsWidgets);
      expect(find.byType(Dialog), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('inventory balances and movement ledger show product name instead of UUID (B09)', (tester) async {
      final env = await boot(tester);
      final unit = await getIt<ProductRepository>().createUnit(
        'Piece',
        'pc',
        merchantId: env.merchant.id,
      );
      await getIt<ProductRepository>().saveProduct(
        Product(
          id: 'uuid-product-1234',
          merchantId: env.merchant.id,
          name: 'rice',
          baseUnit: unit,
          defaultSellingPrice: const Money(900),
          purchaseCost: const Money(500),
        ),
        branchId: env.branch.id,
        initialStock: const Quantity(4),
      );
      final router = createAppRouter(initialLocation: '/inventory');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      expect(find.text('rice'), findsOneWidget);
      expect(find.textContaining('uuid-product-1234'), findsNothing);

      await tester.tap(find.textContaining('Movements'));
      await tester.pumpAndSettle();
      expect(find.text('rice'), findsOneWidget);
      expect(find.textContaining('uuid-product-1234'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('products empty filtered category distinguishes from empty catalog and resets cleanly (B13)', (tester) async {
      final env = await boot(tester);
      final products = getIt<ProductRepository>();
      final catPantry = await products.createCategory(
        'Pantry',
        merchantId: env.merchant.id,
        branchId: env.branch.id,
      );
      await products.createCategory(
        'Dairy',
        merchantId: env.merchant.id,
        branchId: env.branch.id,
      );
      final unit = await products.createUnit('Piece', 'pc', merchantId: env.merchant.id);
      await products.saveProduct(
        Product(
          id: 'prod-rice',
          merchantId: env.merchant.id,
          categoryId: catPantry.id,
          name: 'rice',
          baseUnit: unit,
          defaultSellingPrice: const Money(900),
          purchaseCost: const Money(500),
        ),
        branchId: env.branch.id,
        initialStock: const Quantity(4),
      );
      final router = createAppRouter(initialLocation: '/products');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dairy'));
      await tester.pumpAndSettle();
      expect(find.text('No matching products'), findsOneWidget);
      expect(find.text('No products added yet'), findsNothing);

      await tester.tap(find.text('Reset Filters'));
      await tester.pumpAndSettle();
      expect(find.text('rice'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('Home attention card shows neutral loading before resolving (B14)', (tester) async {
      await boot(tester);
      final fake = _DelayedReports();
      await getIt.unregister<ReportRepository>();
      getIt.registerSingleton<ReportRepository>(fake);

      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Loading stock and receivable alerts...'), findsOneWidget);
      expect(find.textContaining('Unable to load stock and receivable alerts'), findsNothing);

      fake.daily.completeError(Exception('offline'));
      fake.inventory.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('money transfer dialog allows error wrapping without clipping (B17)', (tester) async {
      final env = await boot(tester, size: const Size(360, 640));
      final parties = getIt<PartyRepository>();
      await parties.seedDefaultPartiesIfEmpty(env.merchant.id, env.branch.id);
      final accounts = await parties.getMoneyAccounts(
        merchantId: env.merchant.id,
        branchId: env.branch.id,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MoneyTransferDialog(
              moneyAccounts: accounts.isNotEmpty
                  ? accounts
                  : [
                      MoneyAccount(
                        id: 'a1',
                        merchantId: env.merchant.id,
                        branchId: env.branch.id,
                        name: 'Drawer',
                        type: MoneyAccountType.cash,
                      ),
                    ],
              merchantId: env.merchant.id,
              branchId: env.branch.id,
              partyRepository: parties,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Transfer'));
      await tester.pumpAndSettle();
      final errorText = find.text('Enter a positive amount matching currency precision');
      expect(errorText, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
