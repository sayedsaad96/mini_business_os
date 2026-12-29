import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/widgets/active_staff_badge.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/presentation/dialogs/sale_checkout_dialog.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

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

  Future<({AppDatabase db, Merchant merchant, Branch branch})> bootEnv({
    required String lang,
    required String initialLocation,
    bool openShift = false,
  }) async {
    resetAppRouter(initialLocation: initialLocation);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: Locale(lang)),
    );
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Phase 2 QA',
      customPreset: BusinessPreset.garmentSupplies,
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
    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    await getIt<PartyRepository>().seedDefaultPartiesIfEmpty(
      merchant.id,
      branch.id,
    );
    if (openShift) {
      await getIt<ShiftRepository>().openShift(
        merchantId: merchant.id,
        branchId: branch.id,
        openingCash: const Money(10000),
      );
    }
    final unit = await getIt<ProductRepository>().createUnit(
      'Piece',
      'pc',
      merchantId: merchant.id,
    );
    await getIt<ProductRepository>().saveProduct(
      Product(
        id: 'prod-p2-1',
        merchantId: merchant.id,
        name: 'Silk Thread',
        barcode: '622000777',
        baseUnit: unit,
        defaultSellingPrice: const Money(3500),
        purchaseCost: const Money(2000),
      ),
      branchId: branch.id,
      initialStock: const Quantity(20),
    );
    return (db: db, merchant: merchant, branch: branch);
  }

  group('Phase 2 — Merchant Home (دفتر اليوم)', () {
    testWidgets(
      'renders full role pill, shift state transitions, 5 core verbs, and grouped directory in AR & EN',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 900);
        addTearDown(tester.view.reset);

        // Arabic with closed shift
        final arEnv = await bootEnv(lang: 'ar', initialLocation: '/home');
        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final badgeRole = find.descendant(
          of: find.byType(ActiveStaffBadge),
          matching: find.text('مالك المنشأة'),
        );
        expect(badgeRole, findsOneWidget);
        expect(
          tester.widget<Text>(badgeRole).overflow,
          isNot(TextOverflow.ellipsis),
        );
        expect(find.text('لا توجد وردية مفتوحة'), findsOneWidget);
        expect(find.text('فتح وردية'), findsOneWidget);
        for (final verb in ['بعت', 'قبضت', 'اشتريت', 'دفعت', 'صرفت']) {
          expect(find.text(verb), findsOneWidget);
        }
        expect(find.text('العمليات والمخزون'), findsOneWidget);
        expect(find.text('الإدارة والنظام'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await arEnv.db.close();

        // English with open shift & reduced motion
        final enEnv = await bootEnv(
          lang: 'en',
          initialLocation: '/home',
          openShift: true,
        );
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        expect(find.textContaining('Shift open since'), findsOneWidget);
        expect(find.text('Manage shift'), findsOneWidget);
        for (final verb in ['Sold', 'Collected', 'Bought', 'Paid', 'Spent']) {
          expect(find.text(verb), findsOneWidget);
        }
        expect(find.text('Operations & Stock'), findsOneWidget);
        expect(find.text('Management & System'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await enEnv.db.close();
      },
    );

    testWidgets('Home renders without overflow at 320x640, 360x800 and 2.0x text scale', (
      tester,
    ) async {
      final env = await bootEnv(lang: 'ar', initialLocation: '/home');
      addTearDown(env.db.close);
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });

      for (final c in [
        (size: const Size(320, 640), scale: 1.0),
        (size: const Size(360, 800), scale: 1.0),
        (size: const Size(360, 800), scale: 2.0),
      ]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = c.size;
        tester.platformDispatcher.textScaleFactorTestValue = c.scale;

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'Home overflow at ${c.size} scale=${c.scale}',
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  group('Phase 2 — POS toolbar, breakpoints, mobile bar, and shortcuts', () {
    testWidgets(
      'permanent scanner & search labels render without overflow across breakpoint matrix',
      (tester) async {
        final env = await bootEnv(lang: 'ar', initialLocation: '/pos');
        addTearDown(env.db.close);
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        for (final c in [
          (size: const Size(320, 640), scale: 1.0),
          (size: const Size(360, 800), scale: 1.0),
          (size: const Size(360, 800), scale: 2.0),
          (size: const Size(799, 900), scale: 1.0),
          (size: const Size(800, 900), scale: 1.0),
          (size: const Size(801, 900), scale: 1.0),
          (size: const Size(1200, 900), scale: 1.0),
        ]) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = c.size;
          tester.platformDispatcher.textScaleFactorTestValue = c.scale;

          await tester.pumpAndSettle();

          expect(find.text('مسح الباركود'), findsOneWidget);
          expect(
            find.textContaining('بحث الأصناف'),
            findsOneWidget,
            reason: 'Missing search label at ${c.size} scale=${c.scale}',
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'POS overflow at ${c.size} scale=${c.scale}',
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'resizing across 799/800/801 preserves cart; mobile bar respects reduced motion',
      (tester) async {
        final env = await bootEnv(lang: 'en', initialLocation: '/pos');
        addTearDown(env.db.close);
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });

        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(799, 900);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        expect(find.text('Scan barcode'), findsOneWidget);
        expect(find.text('Search items'), findsOneWidget);

        await tester.tap(find.text('Silk Thread'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos-mobile-bottom-bar')), findsOneWidget);
        expect(find.text('35.00 EGP'), findsWidgets);

        for (final w in [800.0, 801.0, 799.0]) {
          tester.view.physicalSize = Size(w, 900);
          await tester.pumpAndSettle();
          expect(find.text('35.00 EGP'), findsWidgets);
          expect(
            find.byKey(const Key('pos-mobile-bottom-bar')),
            w < 800 ? findsOneWidget : findsNothing,
          );
        }
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'F2 focuses search field and F4 opens checkout review without posting a sale',
      (tester) async {
        final env = await bootEnv(lang: 'en', initialLocation: '/pos');
        addTearDown(env.db.close);
        addTearDown(tester.view.reset);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 900);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        final searchEditable = tester.widget<EditableText>(
          find.descendant(
            of: find.widgetWithText(TextField, 'Search by item name or code...'),
            matching: find.byType(EditableText),
          ),
        );
        expect(searchEditable.focusNode.hasFocus, isTrue);

        // Add product then press F4 to open checkout review dialog (no posting)
        await tester.tap(find.text('Silk Thread'));
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();

        expect(find.byType(SaleCheckoutDialog), findsOneWidget);
        expect(await env.db.select(env.db.sales).get(), isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
