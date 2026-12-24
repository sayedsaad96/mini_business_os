import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/widgets/active_staff_badge.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/repositories/sync_repository.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_cubit.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/sync_status_badge.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/sync_status_sheet.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/app_mode_switcher.dart';

import 'support/staff_pin_fixture.dart';

void main() {
  testWidgets('owner route uses the authenticated merchant and labels local data', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'جهاز الاختبار',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'),
      isTrue,
    );
    resetAppRouter(initialLocation: '/owner');
    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();

    expect(find.text('بيانات محلية'), findsOneWidget);
    expect(find.text('الفرع الرئيسي (الأزهر)'), findsOneWidget);
    expect(find.text('محدث الآن'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets(
    'a disabled employee session shows the approved revocation message with '
    'Lock Session and Switch User actions',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: db);
      await getIt<ActivationRepository>().activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'جهاز الاختبار',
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
      await (db.update(db.users)..where((row) => row.id.equals(owner.id)))
          .write(
            UsersCompanion(
              disabledAt: Value(DateTime.utc(2026, 12, 24, 9)),
            ),
          );
      getIt<StaffAuthCubit>().lockSession();
      resetAppRouter(initialLocation: '/owner');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          'تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، '
          'ولا يمكن تنفيذ عمليات جديدة.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('revoked-session-message')), findsOneWidget);
      expect(find.text('قفل الجلسة'), findsOneWidget);
      expect(find.text('تبديل المستخدم'), findsOneWidget);
      expect(find.text('تسجيل الدخول'), findsOneWidget);

      // Locking an already-revoked session keeps the warning visible.
      await tester.tap(find.text('قفل الجلسة'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('revoked-session-message')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );

  testWidgets('activated home reuses its sync controller across layouts', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(activationCode: 'ACT-GARMENT-2026', deviceName: 'جهاز الكاشير الرئيسي', ownerPin: '7416');
    final controllers = <SyncCubit>[];
    await getIt.unregister<SyncCubit>();
    getIt.registerFactoryParam<SyncCubit, String?, String?>((merchant, branch) {
      final controller = SyncCubit(
        syncRepository: getIt<SyncRepository>(),
        connectivityService: getIt<ConnectivityService>(),
        merchantId: merchant!,
        branchId: branch,
      );
      controllers.add(controller);
      return controller;
    });
    resetAppRouter();
    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();
    expect(find.text('محل البركة لمستلزمات الملابس'), findsOneWidget);
    expect(find.text('الفرع الرئيسي (الأزهر)'), findsOneWidget);
    for (final action in ['بعت', 'اشتريت', 'قبضت', 'دفعت', 'صرفت']) {
      expect(find.text(action), findsOneWidget);
    }
    expect(find.byType(SyncStatusBadge), findsOneWidget);
    final controller = controllers.single;
    tester.view.physicalSize = const Size(600, 1000);
    await tester.pump();
    await tester.tap(find.byTooltip('إجراءات المتجر'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(SyncStatusBadge));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SyncStatusSheet), findsOneWidget);
    expect(controllers, [controller]);

    final syncSheet = tester.element(find.byType(SyncStatusSheet));
    Navigator.of(syncSheet).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final compactBadge = tester.element(find.byType(SyncStatusBadge));
    Navigator.of(compactBadge).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(controller.isClosed, isTrue);
    await db.close();
  });

  for (final width in [320.0, 800.0, 1280.0]) {
    testWidgets('home actions remain reachable at $width with large RTL text', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); tester.platformDispatcher.clearTextScaleFactorTestValue(); });
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: db);
      await getIt<ActivationRepository>().activateDevice(activationCode: 'ACT-GARMENT-2026', deviceName: 'جهاز', ownerPin: '7416');
      await db.customStatement("UPDATE merchants SET business_name = 'متجر طويل جداً لمستلزمات الملابس والتجارة العامة والفروع المتعددة'");
      resetAppRouter(initialLocation: '/home');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      expect(Directionality.of(tester.element(find.byType(Scaffold).first)), TextDirection.rtl);
      expect(tester.takeException(), isNull);
      expect(find.text('متجر طويل جداً لمستلزمات الملابس والتجارة العامة والفروع المتعددة'), findsOneWidget);
      expect(find.text('الفرع الرئيسي (الأزهر)'), findsOneWidget);
      await tester.tap(find.byTooltip('إجراءات المتجر'));
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ActiveStaffBadge), findsOneWidget);
      expect(find.byType(SyncStatusBadge), findsOneWidget);
      expect(find.byType(AppModeSwitcher), findsOneWidget);
      await tester.tap(find.byType(ActiveStaffBadge));
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      expect(find.text('تبديل الموظف النشط'), findsOneWidget);
      Navigator.of(tester.element(find.byType(ActiveStaffBadge))).pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      expect(find.text('المزامنة السحابية وقائمة الانتظار'), findsOneWidget);
      Navigator.of(tester.element(find.byType(ActiveStaffBadge))).pop();
      await tester.pump(); await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('app_mode_switcher_btn')));
      expect(appRouter.routeInformationProvider.value.uri.path, '/owner');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await db.close();
    });
  }
}
