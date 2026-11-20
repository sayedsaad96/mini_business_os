import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';

void main() {
  late AppDatabase testDb;

  setUp(() async {
    testDb = AppDatabase.forTesting(NativeDatabase.memory());
    await setupInjection(testDb: testDb);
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

    testWidgets('can activate device and navigate to Merchant Home', (tester) async {
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Tap activate button (code is pre-filled with demo ACT-GARMENT-2026)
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
