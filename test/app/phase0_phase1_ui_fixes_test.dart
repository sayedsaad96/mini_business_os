import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/design/app_icons.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/core/ui/app_card.dart';
import 'package:mini_business_os/core/ui/camera_scanner_screen.dart';
import 'package:mini_business_os/core/ui/status_pill.dart';
import 'package:mini_business_os/core/design/app_tone.dart';
import 'package:mini_business_os/core/design/app_colors.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_action.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/manager_override_dialog.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/staff_switch_dialog.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_validation_result.dart';
import 'package:mini_business_os/features/backup/presentation/dialogs/backup_inspect_dialog.dart';
import 'package:mini_business_os/features/backup/presentation/dialogs/restore_confirm_dialog.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/dialogs/sale_checkout_dialog.dart';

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

  Future<({AppDatabase db, String merchantId, String branchId, Product product})>
  bootPosEnv(String lang) async {
    resetAppRouter(initialLocation: '/pos');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: Locale(lang)),
    );
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'QA POS',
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
    final unit = await getIt<ProductRepository>().createUnit(
      'Piece',
      'pc',
      merchantId: merchant.id,
    );
    final product = Product(
      id: 'prod-phase0-1',
      merchantId: merchant.id,
      name: 'Cotton Thread',
      barcode: '622000999',
      baseUnit: unit,
      defaultSellingPrice: const Money(3500),
      purchaseCost: const Money(2000),
    );
    await getIt<ProductRepository>().saveProduct(
      product,
      branchId: branch.id,
      initialStock: const Quantity(20),
    );
    return (
      db: db,
      merchantId: merchant.id,
      branchId: branch.id,
      product: product,
    );
  }

  group('Phase 0 — Mobile POS cart modal updates live', () {
    testWidgets('incrementing quantity inside mobile cart modal updates UI immediately', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final env = await bootPosEnv('ar');
      addTearDown(env.db.close);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cotton Thread'));
      await tester.pumpAndSettle();

      // Open mobile cart modal via cart icon in bottom bar
      await tester.tap(find.byIcon(AppIcons.cart));
      await tester.pumpAndSettle();

      expect(find.text('35.00 ج.م'), findsWidgets);

      final plusBtn = find.byTooltip('زيادة الكمية');
      expect(plusBtn, findsOneWidget);
      await tester.tap(plusBtn);
      await tester.pumpAndSettle();

      expect(find.text('70.00 ج.م'), findsWidgets);
      expect(find.text('2'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  group('Phase 0 + 1 — SaleCheckoutDialog responsive labels, Arabic digits, overpayment', () {
    testWidgets(
      'payment mode labels never truncate at 320x640, 360x800, 1200x900 and 2.0x text scale',
      (tester) async {
        final env = await bootPosEnv('ar');
        addTearDown(env.db.close);
        final posCubit = getIt<PosCubit>();
        await posCubit.init();
        posCubit.addToCart(env.product);

        final matrix = [
          (size: const Size(320, 640), scale: 1.0, lang: 'ar'),
          (size: const Size(360, 800), scale: 1.0, lang: 'ar'),
          (size: const Size(360, 800), scale: 2.0, lang: 'ar'),
          (size: const Size(1200, 900), scale: 1.0, lang: 'ar'),
          (size: const Size(320, 640), scale: 1.0, lang: 'en'),
          (size: const Size(360, 800), scale: 2.0, lang: 'en'),
        ];

        for (final c in matrix) {
          tester.view.physicalSize = c.size;
          tester.view.devicePixelRatio = 1.0;
          await getIt.unregister<LocaleCubit>();
          getIt.registerSingleton<LocaleCubit>(
            LocaleCubit(initialLocale: Locale(c.lang)),
          );
          final labels = c.lang == 'ar'
              ? ['نقدي', 'آجل', 'مقسّم']
              : ['Cash', 'Credit', 'Split Pay'];

          await tester.pumpWidget(
            BlocProvider<PosCubit>.value(
              value: posCubit,
              child: MaterialApp(
                locale: Locale(c.lang),
                theme: AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: c.size,
                    textScaler: TextScaler.linear(c.scale),
                  ),
                  child: const Directionality(
                    textDirection: TextDirection.rtl,
                    child: Scaffold(body: SaleCheckoutDialog()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final label in labels) {
            final finder = find.text(label);
            expect(
              finder,
              findsOneWidget,
              reason: 'Missing label "$label" at ${c.size} scale=${c.scale} lang=${c.lang}',
            );
            final textWidget = tester.widget<Text>(finder);
            expect(
              textWidget.overflow,
              isNot(TextOverflow.ellipsis),
              reason: 'Label "$label" must not use ellipsis',
            );
          }
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/error at ${c.size} scale=${c.scale} lang=${c.lang}',
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await posCubit.close();
        tester.view.reset();
      },
    );

    testWidgets(
      'preserves entered values across mode switches, parses Arabic digits, and blocks split overpayment',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final env = await bootPosEnv('ar');
        addTearDown(env.db.close);
        final posCubit = getIt<PosCubit>();
        await posCubit.init();
        posCubit.addToCart(env.product); // 35.00 EGP

        await tester.pumpWidget(
          BlocProvider<PosCubit>.value(
            value: posCubit,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(body: SaleCheckoutDialog()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter Arabic-Indic digits: 50.25 -> change due should be 15.25
        final cashField = find.byType(TextField).at(1);
        await tester.enterText(cashField, '٥٠٫٢٥');
        await tester.pumpAndSettle();
        expect(find.text('الباقي للعميل:'), findsOneWidget);
        expect(find.text(const Money(1525).formatArabic()), findsOneWidget);

        // Switch to Split mode and over-allocate with Arabic digits (40.00 > 35.00)
        await tester.tap(find.text('مقسّم'));
        await tester.pumpAndSettle();

        final firstSplitField = find.byType(TextField).at(1);
        await tester.enterText(firstSplitField, '٤٠');
        await tester.pumpAndSettle();

        expect(find.text('المبلغ الموزع يتجاوز إجمالي الفاتورة بـ:'), findsOneWidget);
        expect(find.text('+ 5.00 ج.م'), findsOneWidget);
        final splitConfirmBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'تأكيد الدفع المتعدد'),
        );
        expect(splitConfirmBtn.onPressed, isNull);

        // Switch back to Cash and confirm entered value was preserved
        await tester.tap(find.text('نقدي'));
        await tester.pumpAndSettle();
        expect(find.text('٥٠٫٢٥'), findsOneWidget);
        expect(find.text(const Money(1525).formatArabic()), findsOneWidget);

        // Switch back to Split and confirm split value was preserved
        await tester.tap(find.text('مقسّم'));
        await tester.pumpAndSettle();
        expect(find.text('٤٠'), findsOneWidget);

        // Enter invalid text in cash field and confirm submit disabled
        await tester.tap(find.text('نقدي'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(1), '12.345');
        await tester.pumpAndSettle();
        final cashConfirmBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'إتمام الدفع وتسجيل الفاتورة'),
        );
        expect(cashConfirmBtn.onPressed, isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await posCubit.close();
      },
    );
  });

  group('Phase 1 — AppCard / Pressable keyboard focus & Semantics', () {
    testWidgets('Enter and Space activate interactive AppCard once; disabled never activates', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var taps = 0;
        var nextTaps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  AppCard(
                    key: const Key('interactive-card'),
                    onTap: () => taps++,
                    child: const Text('Interactive'),
                  ),
                  const AppCard(
                    key: Key('disabled-card'),
                    child: Text('Disabled'),
                  ),
                  TextButton(
                    key: const Key('next-button'),
                    onPressed: () => nextTaps++,
                    child: const Text('Next'),
                  ),
                ],
              ),
            ),
          ),
        );

        final semantics = tester.getSemantics(find.byKey(const Key('interactive-card')));
        expect(semantics.flagsCollection.isButton, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(taps, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(taps, 2);

        // Next Tab must skip the disabled card and land directly on next-button.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(taps, 2);
        expect(nextTaps, 1);
      } finally {
        handle.dispose();
      }
    });
  });

  group('Phase 1 — StatusPill high-contrast foreground', () {
    testWidgets('filled StatusPill uses onContainer color in light and dark themes', (
      tester,
    ) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: StatusPill(
                label: 'Active',
                tone: AppTone.success,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final expected = theme.extension<AppSemanticColors>()!.successOnContainer;
        final text = tester.widget<Text>(find.text('Active'));
        expect(text.style?.color, expected);
      }
    });
  });

  group('Phase 1 — PIN keypads (ManagerOverrideDialog & StaffSwitchDialog)', () {
    testWidgets('ManagerOverrideDialog has 48dp buttons, backspace tooltip, and keyboard Escape', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await bootPosEnv('en');
        addTearDown(env.db.close);

        Object? result = 'sentinel';
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<Object?>(
                      context: context,
                      builder: (_) => ManagerOverrideDialog(
                        merchantId: env.merchantId,
                        branchId: env.branchId,
                        requestedByUserId: 'cashier-1',
                        action: const ApprovalAction(
                          type: ApprovalActionType.discount,
                          targetEntityId: 'sale-1',
                          targetEntityDescription: 'INV-1',
                          requestedPercent: 12,
                        ),
                        policyLimitDescription: 'Cashier max 5%',
                        requiredRole: UserRole.manager,
                      ),
                    );
                  },
                  child: const Text('Open Override'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Override'));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Backspace'), findsOneWidget);
        expect(
          tester.getSize(find.widgetWithText(OutlinedButton, '5')).height,
          greaterThanOrEqualTo(48),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(result, isFalse);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('StaffSwitchDialog supports hardware Escape and passes labeledTapTargetGuideline', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final env = await bootPosEnv('en');
        addTearDown(env.db.close);

        bool closed = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    await showDialog<void>(
                      context: context,
                      builder: (_) => StaffSwitchDialog(
                        merchantId: env.merchantId,
                        branchId: env.branchId,
                      ),
                    );
                    closed = true;
                  },
                  child: const Text('Open Switch'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Switch'));
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(closed, isTrue);
      } finally {
        handle.dispose();
      }
    });
  });

  group('Phase 1 — CameraScannerScreen manual entry fallback', () {
    testWidgets(
      'returns manually entered barcode when camera is unavailable',
      (tester) async {
        String? scanned;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    scanned = await scanWithCamera(context);
                  },
                  child: const Text('Scan'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Scan'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('camera-scanner-manual-input')),
          ' 622000123456 ',
        );
        await tester.tap(find.byKey(const Key('camera-scanner-manual-submit')));
        await tester.pumpAndSettle();

        expect(scanned, '622000123456');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });

  group('Phase 1 — Backup dialogs dark mode & 360x640 layout', () {
    testWidgets('BackupInspectDialog and RestoreConfirmDialog render without overflow in light & dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final manifest = BackupManifest(
        schemaVersion: 1,
        createdAt: DateTime(2026, 12, 29, 10, 30),
        merchantId: 'merchant-very-long-id-12345',
        merchantName: 'Al-Baraka Garment Supplies Store',
        branchName: 'Main Branch Downtown Cairo',
        checksum: BackupPackage.computeChecksum(const {}),
        entityCounts: const {'products': 120, 'sales': 450},
      );
      final validation = BackupValidationResult.success(
        package: BackupPackage(manifest: manifest, data: const {}),
        isMerchantMatch: true,
        isSchemaSupported: true,
      );

      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: BackupInspectDialog(
                validation: validation,
                onProceedToRestore: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: RestoreConfirmDialog(
                merchantName: 'Backup Store Name',
                currentMerchantName: 'Current Active Store',
                isMerchantMatch: false,
                onConfirmRestore: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Current Active Store'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
