import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/presentation/widgets/active_staff_badge.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/sync_status_badge.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/app_mode_switcher.dart';

import 'support/staff_pin_fixture.dart';

void main() {
  testWidgets('MiniBusinessOSApp renders and navigates to home shell when activated', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(activationCode: 'ACT-GARMENT-2026', deviceName: 'جهاز الكاشير الرئيسي', ownerPin: '7416');
    resetAppRouter();
    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();
    expect(find.text('محل البركة لمستلزمات الملابس'), findsOneWidget);
    expect(find.text('الفرع الرئيسي (الأزهر)'), findsOneWidget);
    for (final action in ['بعت', 'اشتريت', 'قبضت', 'دفعت', 'صرفت']) {
      expect(find.text(action), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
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
