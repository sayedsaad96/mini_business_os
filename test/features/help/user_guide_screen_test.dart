import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app_strings.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/features/help/data/user_guide_loader.dart';
import 'package:mini_business_os/features/help/presentation/screens/user_guide_screen.dart';

Widget _wrap(Widget child, {Locale locale = const Locale('ar')}) =>
    AppLocaleScope(
      locale: locale,
      child: MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.lightTheme,
        home: child,
      ),
    );

void main() {
  test('guide_content.json loads all 12 chapters, FAQ, and valid screenshot paths', () async {
    UserGuideLoader.clearCache();
    final doc = await UserGuideLoader().load();
    expect(doc.chapters.length, 12);
    expect(doc.totalSections, greaterThanOrEqualTo(30));
    expect(doc.faq.length, greaterThanOrEqualTo(8));
    for (final ch in doc.chapters) {
      for (final sec in ch.sections) {
        final file = File(sec.assetPath);
        expect(file.existsSync(), isTrue, reason: 'Missing ${sec.assetPath}');
      }
    }
  });

  testWidgets('search filters sections and reset restores full guide', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const UserGuideScreen()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('guide-section-activation')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('user-guide-search-field')),
      'تخطيط احتياجات الخامات',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guide-section-mrp')), findsOneWidget);
    expect(find.byKey(const Key('guide-section-activation')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('user-guide-search-field')),
      'zzzz-no-match-9999',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('user-guide-reset-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('user-guide-reset-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guide-section-activation')), findsOneWidget);
  });

  testWidgets('tapping screenshot opens zoom dialog', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const UserGuideScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('guide-screenshot-activation')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('user-guide-zoom-dialog')), findsOneWidget);
  });

  for (final width in const [320.0, 360.0, 1280.0]) {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      testWidgets(
        'renders without overflow at ${width.toInt()}px (${locale.languageCode})',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 900);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(_wrap(const UserGuideScreen(), locale: locale));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
