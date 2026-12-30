import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/ui/page_layout.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';

import '../support/layout_fonts.dart';
import '../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadLayoutFonts);

  testWidgets('fields reflow within a panel without losing focus or edits', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final panelWidth = ValueNotifier(600.0);
    addTearDown(panelWidth.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: panelWidth,
            builder: (context, width, _) => SizedBox(
              width: width,
              child: AdaptiveFormRow(
                children: [
                  const TextField(),
                  TextField(focusNode: focus),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final fields = find.byType(TextField);
    expect(tester.getTopLeft(fields.first).dy, tester.getTopLeft(fields.last).dy);
    await tester.enterText(fields.last, '123');
    panelWidth.value = 300;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(fields.last).dy, greaterThan(tester.getBottomLeft(fields.first).dy));
    expect(tester.getSize(fields.last).width, 300);
    expect(focus.hasFocus, isTrue);
    expect(find.text('123'), findsOneWidget);
  });

  const routes = [
    '/activation',
    '/products',
    '/products/catalog-setup',
    '/products/new',
    '/inventory',
    '/inventory/warehouses',
    '/manufacturing/boms',
    '/manufacturing/boms/new',
    '/manufacturing/orders',
    '/manufacturing/orders/new',
    '/manufacturing/mrp',
    '/parties',
    '/parties/customers/new',
    '/parties/suppliers/new',
    '/cheques',
    '/pos',
    '/sales',
    '/purchases',
    '/purchases/new',
    '/receipts/new',
    '/disbursements/new',
    '/expenses',
    '/expenses/new',
    '/shifts',
    '/returns',
    '/returns/new',
    '/exchanges/new',
    '/staff',
    '/staff/policies',
    '/staff/audit',
    '/reports',
    '/backup',
    '/settings',
    '/owner',
    '/owner/decisions',
    '/owner/branches',
  ];
  for (final path in routes) {
    for (final lang in ['ar', 'en']) {
      testWidgets('responsive $path $lang', (tester) async {
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.devicePixelRatio = 1;
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await setupTestInjection(testDb: db);
        await getIt.unregister<LocaleCubit>();
        getIt.registerSingleton<LocaleCubit>(LocaleCubit(initialLocale: Locale(lang)));
        if (path != '/activation') {
          await getIt<ActivationRepository>().activateDevice(
            activationCode: 'ACT-GARMENT-2026',
            deviceName: 'QA',
            ownerPin: '7416',
          );
          final owner = await db.select(db.users).getSingle();
          expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'), isTrue);
        }
        final router = createAppRouter(initialLocation: path);
        addTearDown(router.dispose);
        for (final (width, height, scale) in [
          (320.0, 568.0, 1.3),
          (360.0, 640.0, 1.6),
          (640.0, 320.0, 1.0),
          (1024.0, 720.0, 1.0),
        ]) {
          tester.view.physicalSize = Size(width, height);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(MiniBusinessOSApp(router: router));
          await tester.pumpAndSettle(
            const Duration(milliseconds: 100),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 5),
          );
          expect(tester.takeException(), isNull, reason: '$path $width $lang');
          expect(router.routeInformationProvider.value.uri.path, path);
          expect(find.byType(Scaffold), findsWidgets);
          if (path == '/reports' || path == '/parties') {
            final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
            for (var index = 1; index <= tabs.length; index++) {
              tabs.animateTo(index % tabs.length);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: '$path tab ${tabs.index} at $width ($lang)');
            }
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}
