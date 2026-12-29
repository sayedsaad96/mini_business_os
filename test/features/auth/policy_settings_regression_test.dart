import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';

import '../../support/staff_pin_fixture.dart';

class _FailSecondPolicyWrite extends PolicyRepositoryImpl {
  _FailSecondPolicyWrite(super.db);
  int _calls = 0;

  @override
  Future<void> savePolicy(PolicyLimit policy) async {
    if (++_calls == 2) {
      throw StateError('Simulated failure on manager policy write');
    }
    await super.savePolicy(policy);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Policy settings atomic save and validation (A03, A04)', () {
    testWidgets('rolls back all role writes and shows error when second role write fails (A03)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 2200);
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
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
      await getIt.unregister<PolicyRepository>();
      getIt.registerSingleton<PolicyRepository>(_FailSecondPolicyWrite(db));
      // Synced role rows have server-generated IDs, unlike locally created ones.
      await db.into(db.policyLimits).insert(
        PolicyLimitsCompanion.insert(
          id: 'synced-manager',
          merchantId: owner.merchantId,
          role: 'manager',
        ),
      );

      final router = createAppRouter(initialLocation: '/staff/policies');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '17');
      await tester.tap(find.text('حفظ السياسات'));
      await tester.pumpAndSettle();

      expect((await db.select(db.policyLimits).get()).single.id, 'synced-manager');
      expect(find.text('تم حفظ وتطبيق سياسات الصلاحيات بنجاح'), findsNothing);
      expect(find.textContaining('فشل حفظ السياسة'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '17');

      await tester.tap(find.text('حفظ السياسات'));
      await tester.pumpAndSettle();
      final saved = await db.select(db.policyLimits).get();
      expect(saved, hasLength(2));
      expect(saved.singleWhere((p) => p.role == 'cashier').maxDiscountPercent, 17);
      final manager = saved.singleWhere((p) => p.role == 'manager');
      expect(manager.id, 'synced-manager');
      expect(manager.maxShiftVarianceCents, 0, reason: 'Hidden limits must survive a retry');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('rejects invalid percentages and amounts without writing to SQLite (A04)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 2200);
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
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

      final router = createAppRouter(initialLocation: '/staff/policies');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      for (final invalidPercent in ['125', '-5', '', 'abc', '12.5', '9' * 40]) {
        await tester.enterText(find.byType(TextField).first, invalidPercent);
        await tester.tap(find.text('حفظ السياسات'));
        await tester.pumpAndSettle();

        expect(
          await db.select(db.policyLimits).get(),
          isEmpty,
          reason: 'Invalid discount "$invalidPercent" must not persist',
        );
        expect(find.text('تم حفظ وتطبيق سياسات الصلاحيات بنجاح'), findsNothing);
      }

      // Restore valid discount, then try invalid money values.
      await tester.enterText(find.byType(TextField).first, '10');
      for (final invalidMoney in ['-10', '12.3.4']) {
        await tester.enterText(find.byType(TextField).at(1), invalidMoney);
        await tester.tap(find.text('حفظ السياسات'));
        await tester.pumpAndSettle();

        expect(
          await db.select(db.policyLimits).get(),
          isEmpty,
          reason: 'Invalid amount "$invalidMoney" must not persist',
        );
        expect(find.text('تم حفظ وتطبيق سياسات الصلاحيات بنجاح'), findsNothing);
      }

      // Valid boundary save persists both roles atomically.
      await tester.enterText(find.byType(TextField).first, '0');
      await tester.enterText(find.byType(TextField).at(1), '500');
      await tester.enterText(find.byType(TextField).at(4), '100');
      await tester.tap(find.text('حفظ السياسات'));
      await tester.pumpAndSettle();

      final rows = await db.select(db.policyLimits).get();
      expect(rows, hasLength(2));
      expect(
        rows.singleWhere((r) => r.role == 'cashier').maxDiscountPercent,
        0,
      );
      expect(
        rows.singleWhere((r) => r.role == 'manager').maxDiscountPercent,
        100,
      );
      expect(find.text('تم حفظ وتطبيق سياسات الصلاحيات بنجاح'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    test('repository write boundary rejects out-of-range percents and negative money caps (A04)', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = PolicyRepositoryImpl(db);

      await expectLater(
        repo.savePolicy(
          PolicyLimit(
            id: 'p1',
            merchantId: 'm1',
            role: UserRole.cashier,
            maxDiscountPercent: 125,
            maxRefundAmount: const Money(100),
            maxExpenseAmount: const Money(100),
            maxShiftVariance: const Money(100),
          ),
        ),
        throwsRangeError,
      );
      await expectLater(
        repo.savePolicy(
          PolicyLimit(
            id: 'p2',
            merchantId: 'm1',
            role: UserRole.cashier,
            maxDiscountPercent: 10,
            maxRefundAmount: const Money(-1),
            maxExpenseAmount: const Money(100),
            maxShiftVariance: const Money(100),
          ),
        ),
        throwsRangeError,
      );
      await expectLater(
        repo.saveStaffPolicyOverride(
          merchantId: 'm1',
          userId: 'u1',
          maxExpenseAmountCents: -50,
        ),
        throwsRangeError,
      );
    });
  });
}
