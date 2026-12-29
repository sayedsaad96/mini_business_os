import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/staff_switch_dialog.dart';
import 'package:mini_business_os/features/auth/presentation/screens/staff_management_screen.dart';
import 'package:mini_business_os/features/auth/presentation/widgets/active_staff_badge.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/app_mode_switcher.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_shell_screen.dart';

import '../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> activateAndLock() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Test Register',
      ownerPin: '7416',
    );
    getIt<StaffAuthService>().lockSession();
  }

  Future<void> setDesktopViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets(
    'activating via UI signs in owner, opens /staff, and switches between /home and /owner',
    (tester) async {
      await setDesktopViewport(tester);
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      final demoChip = find.text('محل أقمشة وخياطة (ACT-GARMENT-2026)');
      await tester.ensureVisible(demoChip);
      await tester.tap(demoChip);
      await tester.pump();

      final pinInput = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'رمز PIN للمالك',
      );
      await tester.ensureVisible(pinInput);
      await tester.enterText(pinInput, '7416');

      final activateButton = find.text('تفعيل الجهاز والبدء في التشغيل');
      await tester.ensureVisible(activateButton);
      await tester.tap(activateButton);
      await tester.pumpAndSettle();

      // Owner is automatically signed in on /home.
      expect(getIt<StaffAuthService>().isLocked, isFalse);
      expect(getIt<StaffAuthService>().activeUser?.isOwner, isTrue);
      expect(find.byKey(const Key('home-sign-in-button')), findsNothing);

      // Navigating to /staff provides StaffManagementCubit without crashing.
      appRouter.go('/staff');
      await tester.pumpAndSettle();
      expect(find.byType(StaffManagementScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Return home, switch to owner mode, verify ActiveStaffBadge, switch back.
      appRouter.go('/home');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('app_mode_switcher_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(OwnerShellScreen), findsOneWidget);
      expect(find.byType(ActiveStaffBadge), findsOneWidget);
      expect(find.byType(AppModeSwitcher), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('app_mode_switcher_btn')));
      await tester.pumpAndSettle();
      expect(appRouter.routeInformationProvider.value.uri.path, '/home');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'navigating to /owner while locked shows return-to-home actions and navigates back',
    (tester) async {
      await setDesktopViewport(tester);
      await activateAndLock();
      resetAppRouter(initialLocation: '/owner');

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('locked-return-home-back')), findsOneWidget);
      expect(
        find.byKey(const Key('locked-return-home-button')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('locked-return-home-button')));
      await tester.pumpAndSettle();

      expect(appRouter.routeInformationProvider.value.uri.path, '/home');
      expect(find.byKey(const Key('home-sign-in-button')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'navigating to /owner as cashier shows access denied with return-to-home button',
    (tester) async {
      await setDesktopViewport(tester);
      await activateAndLock();
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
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
      final cashier = await getIt<StaffRepository>().createStaffMember(
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'كاشير اختبار',
        role: UserRole.cashier,
        pin: '4321',
      );
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: cashier.id,
          pin: '4321',
        ),
        isTrue,
      );

      resetAppRouter(initialLocation: '/owner');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('access-denied-message')), findsOneWidget);
      expect(
        find.byKey(const Key('locked-return-home-button')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('locked-return-home-button')));
      await tester.pumpAndSettle();
      expect(appRouter.routeInformationProvider.value.uri.path, '/home');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'home sign-in CTA opens StaffSwitchDialog with keypad ready and unlocks /home and /owner',
    (tester) async {
      await setDesktopViewport(tester);
      await activateAndLock();
      resetAppRouter(initialLocation: '/home');

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      final signInButton = find.byKey(const Key('home-sign-in-button'));
      expect(signInButton, findsOneWidget);

      await tester.tap(signInButton);
      await tester.pumpAndSettle();

      final dialog = find.byType(StaffSwitchDialog);
      expect(dialog, findsOneWidget);
      // PIN keypad is visible immediately because first staff member is selected.
      for (final digit in ['7', '4', '1', '6']) {
        final keyButton = find.descendant(
          of: dialog,
          matching: find.widgetWithText(OutlinedButton, digit),
        );
        expect(keyButton, findsOneWidget);
        await tester.tap(keyButton);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(getIt<StaffAuthService>().isLocked, isFalse);
      expect(find.byKey(const Key('home-sign-in-button')), findsNothing);

      await tester.tap(find.byKey(const Key('app_mode_switcher_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(OwnerShellScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
