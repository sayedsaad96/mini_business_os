import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/presentation/screens/supplier_form_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppDatabase> bootEnglishApp(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1100);
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: const Locale('en')),
    );
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'QA',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    return db;
  }

  group('Party form strict money validation (A07)', () {
    testWidgets('blocks malformed credit limit and opening balance and keeps draft', (tester) async {
      final db = await bootEnglishApp(tester);
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      router.push('/parties/customers/new');
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Test Customer');
      for (final bad in ['12.3.4', '-10', '12.345', 'abc']) {
        await tester.enterText(find.byType(TextField).at(2), bad);
        await tester.enterText(find.byType(TextField).last, '5.0.5');
        await tester.ensureVisible(find.text('Save Customer'));
        await tester.tap(find.text('Save Customer'));
        await tester.pumpAndSettle();

        final customers = (await db.select(db.customers).get())
            .where((c) => c.name == 'Test Customer')
            .toList();
        expect(customers, isEmpty, reason: 'Bad value "$bad" must not save');
        expect(
          find.textContaining('valid non-negative amount'),
          findsNWidgets(2),
        );
        expect(
          tester.widget<TextField>(find.byType(TextField).first).controller!.text,
          'Test Customer',
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('saves valid decimals as exact minor units and allows blanks', (tester) async {
      final db = await bootEnglishApp(tester);
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      router.push('/parties/customers/new');
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Test Customer');
      await tester.enterText(find.byType(TextField).at(2), '12.34');
      await tester.enterText(find.byType(TextField).last, '5.05');
      await tester.ensureVisible(find.text('Save Customer'));
      await tester.tap(find.text('Save Customer'));
      await tester.pumpAndSettle();

      final saved = (await db.select(db.customers).get())
          .singleWhere((c) => c.name == 'Test Customer');
      expect(saved.creditLimit, 1234);
      expect(saved.openingBalance, 505);
      expect(saved.currentBalance, 505);

      router.push('/parties/customers/new');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Blank Money Customer');
      await tester.ensureVisible(find.text('Save Customer'));
      await tester.tap(find.text('Save Customer'));
      await tester.pumpAndSettle();

      final blank = (await db.select(db.customers).get())
          .singleWhere((c) => c.name == 'Blank Money Customer');
      expect(blank.creditLimit, isNull);
      expect(blank.openingBalance, 0);
      expect(blank.currentBalance, 0);

      // Entering a zero credit cap must not remove the limit.
      router.push('/parties/customers/new');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Zero Credit');
      await tester.enterText(find.byType(TextField).at(2), '٠٫٠٠');
      await tester.ensureVisible(find.text('Save Customer'));
      await tester.tap(find.text('Save Customer'));
      await tester.pumpAndSettle();
      final zero = (await db.select(db.customers).get())
          .singleWhere((c) => c.name == 'Zero Credit');
      expect(zero.creditLimit, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('supplier form rejects malformed opening balance and pops created ID', (tester) async {
      final db = await bootEnglishApp(tester);
      String? poppedId;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedId = await context.push<String>('/supplier/new');
                },
                child: const Text('Open'),
              ),
            ),
          ),
          GoRoute(
            path: '/supplier/new',
            builder: (_, _) => const SupplierFormScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'qa');
      await tester.enterText(find.byType(TextField).last, '5.0.5');
      await tester.ensureVisible(find.text('Save Supplier'));
      await tester.tap(find.text('Save Supplier'));
      await tester.pumpAndSettle();

      expect(await db.select(db.suppliers).get(), isEmpty);
      expect(find.textContaining('valid non-negative amount'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '10.25');
      await tester.ensureVisible(find.text('Save Supplier'));
      await tester.tap(find.text('Save Supplier'));
      await tester.pumpAndSettle();

      final supplier = await db.select(db.suppliers).getSingle();
      expect(poppedId, supplier.id);
      expect(supplier.openingBalance, 1025);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
