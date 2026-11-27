import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/reports/presentation/screens/reports_dashboard_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    final actRepo = getIt<ActivationRepository>();
    await actRepo.activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'Main Register',
        ownerPin: '7416',
      customPreset: BusinessPreset.supermarket,
    );
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('ReportsDashboardScreen renders tabs, filters and default daily closing view',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: ReportsDashboardScreen(),
      ),
    );

    await tester.pumpAndSettle();

    // Verify AppBar
    expect(find.text('التقارير والتحليلات واليومية'), findsOneWidget);
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);

    // Verify Tabs
    expect(find.text('إقفال اليومية'), findsOneWidget);
    expect(find.text('المبيعات والأصناف'), findsOneWidget);
    expect(find.text('الأرباح والخسائر'), findsOneWidget);
    expect(find.text('تقييم المخزون'), findsOneWidget);
    expect(find.text('الديون والآجل'), findsOneWidget);

    // Verify Date Filter Chips
    expect(find.text('اليوم'), findsOneWidget);
    expect(find.text('أمس'), findsOneWidget);
    expect(find.text('هذا الأسبوع'), findsOneWidget);
    expect(find.text('هذا الشهر'), findsOneWidget);

    // Verify Daily Closing default view items
    expect(find.text('صافي مبيعات اليوم'), findsOneWidget);
    expect(find.text('عدد فواتير البيع'), findsOneWidget);
    expect(find.text('التحصيل ودفعات البيع'), findsOneWidget);
    expect(find.text('صافي التحصيل المؤكد'), findsOneWidget);
  });

  testWidgets('Switching tabs displays respective report views',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: ReportsDashboardScreen(),
      ),
    );

    await tester.pumpAndSettle();

    // Switch to Sales Tab
    await tester.tap(find.text('المبيعات والأصناف'));
    await tester.pumpAndSettle();
    expect(find.text('صافي المبيعات'), findsOneWidget);
    expect(find.text('الأصناف الأكثر مبيعاً وتحقيقاً للإيرادات'), findsOneWidget);

    // Switch to Profit & Loss Tab
    await tester.tap(find.text('الأرباح والخسائر'));
    await tester.pumpAndSettle();
    expect(find.text('صافي إيراد المبيعات'), findsOneWidget);
    expect(find.text('قائمة الدخل المبسطة (الأرباح والخسائر)'), findsOneWidget);

    // Switch to Inventory Tab
    await tester.tap(find.text('تقييم المخزون'));
    await tester.pumpAndSettle();
    expect(find.text('قيمة المخزون بسعر الشراء'), findsOneWidget);
    expect(find.text('تنبيهات النواقص وإعادة الطلب'), findsOneWidget);

    // Switch to Debts Tab
    await tester.tap(find.text('الديون والآجل'));
    await tester.pumpAndSettle();
    expect(find.text('مستحقات على العملاء (لنا بالخارج)'), findsOneWidget);
    expect(find.text('أعمار ديون العملاء (مخاطر التحصيل)'), findsOneWidget);
    expect(find.text('أرصدة دائنة للعملاء'), findsOneWidget);
    expect(find.text('دفعات مقدّمة للموردين'), findsOneWidget);
    expect(find.text('ديون بلا موعد استحقاق مؤكد'), findsOneWidget);
  });

  testWidgets('Export CSV triggers clipboard copy and snackbar feedback',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: ReportsDashboardScreen(),
      ),
    );

    await tester.pumpAndSettle();

    // Tap Export CSV icon
    await tester.tap(find.byIcon(Icons.file_download_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Verify SnackBar appears with Arabic confirmation
    expect(find.textContaining('تم نسخ بيانات التقرير بتنسيق Excel CSV'), findsOneWidget);
  });
}
