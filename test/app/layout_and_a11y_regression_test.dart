import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/staff_switch_dialog.dart';

import '../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Cairo');
    for (final face in ['Regular', 'SemiBold', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/Cairo-$face.ttf'));
    }
    await font.load();
  });

  const overflowRoutes = [
    '/purchases/new',
    '/receipts/new',
    '/disbursements/new',
    '/expenses/new',
    '/backup',
    '/owner',
    '/owner/decisions',
    '/owner/branches',
    '/reports',
  ];

  testWidgets('all 9 routes render without RenderFlex overflow at 320x640 and 360x640 in AR & EN (C01-C08)', (tester) async {
    for (final width in [320.0, 360.0]) {
      for (final lang in ['ar', 'en']) {
        for (final path in overflowRoutes) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 640);
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          await setupTestInjection(testDb: db);
          await getIt.unregister<LocaleCubit>();
          getIt.registerSingleton<LocaleCubit>(
            LocaleCubit(initialLocale: Locale(lang)),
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
          final router = createAppRouter(initialLocation: path);
          await tester.pumpWidget(MiniBusinessOSApp(router: router));
          await tester.pumpAndSettle(
            const Duration(milliseconds: 100),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 5),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or error on $path at ${width.toInt()}x640 ($lang)',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          router.dispose();
          await db.close();
          tester.view.reset();
        }
      }
    }
  });

  testWidgets('labeledTapTargetGuideline passes on previously flagged routes (C09)', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      for (final path in [
        '/activation',
        '/staff',
        '/staff/audit',
        '/owner',
        '/owner/decisions',
        '/owner/branches',
      ]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 720);
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        await setupTestInjection(testDb: db);
        await getIt.unregister<LocaleCubit>();
        getIt.registerSingleton<LocaleCubit>(
          LocaleCubit(initialLocale: const Locale('en')),
        );
        if (path != '/activation') {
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
        }
        final router = createAppRouter(initialLocation: path);
        await tester.pumpWidget(MiniBusinessOSApp(router: router));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        router.dispose();
        await db.close();
        tester.view.reset();
      }
    } finally {
      handle.dispose();
    }
  });

  testWidgets('StaffSwitchDialog close and backspace controls have accessible names (C10)', (tester) async {
    final handle = tester.ensureSemantics();
    try {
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
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;

      await tester.pumpWidget(
        MiniBusinessOSApp(
          router: createAppRouter(initialLocation: '/home'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StaffSwitchDialog(
              merchantId: merchant.id,
              branchId: branch.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.byTooltip('Backspace'), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } finally {
      handle.dispose();
    }
  });
}
