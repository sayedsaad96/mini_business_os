import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/features/activation/presentation/screens/activation_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase testDb;

  setUp(() async {
    testDb = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: testDb);
  });


  group('ActivationScreen Widget & Flow Tests', () {
    testWidgets('unactivated device opens ActivationScreen with presets and code input', (tester) async {
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Should be redirected to /activation
      expect(find.text('تفعيل النشاط والجهاز التشغيلي'), findsOneWidget);
      expect(find.text('ربط وتفعيل نقطة البيع بالفرع'), findsOneWidget);
      expect(find.text('مستلزمات ملابس وخياطة'), findsOneWidget);
      expect(find.text('سوبرماركت وبقالة'), findsOneWidget);
      expect(find.text('تفعيل الجهاز والبدء في التشغيل'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      final closing = testDb.close();
      await tester.pumpAndSettle();
      await closing;
    });

    testWidgets('production activation shows unavailable status without demo inputs', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: ActivationScreen(mode: ActivationMode.production),
      ));
      await tester.pumpAndSettle();

      expect(find.text(productionActivationUnavailableMessage), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(ActionChip), findsNothing);
      expect(find.text('تفعيل الجهاز والبدء في التشغيل'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await testDb.close();
    });

    testWidgets('a nonactivated production build blocks direct business routes', (tester) async {
      final router = createAppRouter(
        initialLocation: '/sales/legacy-sale',
        activationMode: ActivationMode.production,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, '/activation');
      expect(find.text(productionActivationUnavailableMessage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await testDb.close();
    });

    testWidgets('can activate device and navigate to Merchant Home', (tester) async {
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      final codeInput = find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.hintText?.startsWith('مثال: ACT-GARMENT') == true);
      expect(tester.widget<TextField>(codeInput).controller!.text, isEmpty);
      final demoChip = find.text('محل أقمشة وخياطة (ACT-GARMENT-2026)');
      await tester.ensureVisible(demoChip);
      await tester.tap(demoChip);
      await tester.pump();

      // Activate using the explicitly selected demo code.
      final activateButton = find.text('تفعيل الجهاز والبدء في التشغيل');
      expect(activateButton, findsOneWidget);

      final pinInput = find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'رمز PIN للمالك');
      await tester.ensureVisible(pinInput);
      await tester.enterText(pinInput, '1234');
      await tester.ensureVisible(activateButton);
      await tester.tap(activateButton);
      await tester.pumpAndSettle();

      // Should now be on /home showing merchant and branch name
      expect(find.text('محل البركة لمستلزمات الملابس'), findsOneWidget);
      expect(find.text('الفرع الرئيسي (الأزهر)'), findsOneWidget);
      expect(find.text('نبض النشاط اليوم (Owner Pulse)'), findsOneWidget);
      expect(find.text('بعت'), findsOneWidget);
      expect(find.text('اشتريت'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      final closing = testDb.close();
      await tester.pumpAndSettle();
      await closing;
    });
  });
}
