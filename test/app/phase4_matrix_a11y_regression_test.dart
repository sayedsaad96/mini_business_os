import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/app_strings.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/app/theme_cubit.dart';
import 'package:mini_business_os/app/widgets/home_core_actions.dart';
import 'package:mini_business_os/app/widgets/home_shift_status_bar.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/widgets/active_staff_badge.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/data_freshness_badge.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_shell_screen.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/dialogs/sale_checkout_dialog.dart';
import 'package:mini_business_os/features/shifts/domain/models/cash_shift.dart';

import '../features/owner/owner_cubits_test.dart';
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

  const matrixWidths = [320.0, 360.0, 412.0, 600.0, 799.0, 800.0, 801.0, 840.0, 1200.0];

  Future<({AppDatabase db, String merchantId, String branchId, Product product})>
  bootEnv({
    required String lang,
    required String initialLocation,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    resetAppRouter(initialLocation: initialLocation);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: Locale(lang)),
    );
    if (!getIt.isRegistered<ThemeCubit>()) {
      getIt.registerSingleton<ThemeCubit>(ThemeCubit());
    }
    getIt<ThemeCubit>().setMode(themeMode);

    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Phase 4 QA',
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
      id: 'prod-p4-1',
      merchantId: merchant.id,
      name: 'Linen Thread',
      barcode: '622000444',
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

  ({
    MockOwnerRemoteRepository repo,
    OwnerPulseCubit pulseCubit,
    DecisionInboxCubit inboxCubit,
  })
  buildOwnerFixture() {
    final repo = MockOwnerRemoteRepository();
    final branches = const [
      BranchPulseSummary(
        branchId: 'b-1',
        branchName: 'Main Branch',
        salesToday: 150000,
        salesCountToday: 12,
        activeCashierName: 'Ali',
        hasActiveShift: true,
        pendingApprovalsCount: 1,
        isOnline: true,
      ),
      BranchPulseSummary(
        branchId: 'b-2',
        branchName: 'Second Branch',
        salesToday: 80000,
        salesCountToday: 5,
        activeCashierName: 'Mona',
        hasActiveShift: false,
        pendingApprovalsCount: 0,
        isOnline: true,
      ),
    ];
    repo.metricsToReturn = OwnerPulseMetrics(
      totalSalesToday: 230000,
      salesCountToday: 17,
      totalCollectionsToday: 200000,
      totalExpensesToday: 20000,
      totalReceivables: 300000,
      totalPayables: 100000,
      totalCashInDrawers: 90000,
      branchSummaries: branches,
      freshness: DataFreshness.now(),
    );
    repo.pendingDecisions = [
      DecisionItem(
        id: 'dec-1',
        branchId: 'b-1',
        branchName: 'Main Branch',
        requesterId: 'u-1',
        requesterName: 'Ali',
        category: DecisionCategory.discountOverride,
        title: 'Discount request',
        description: '10% discount',
        requestedValue: 1000,
        thresholdLimit: 0,
        createdAt: DateTime.now(),
      ),
    ];
    return (
      repo: repo,
      pulseCubit: OwnerPulseCubit(repository: repo, merchantId: 'm-1'),
      inboxCubit: DecisionInboxCubit(repository: repo, merchantId: 'm-1'),
    );
  }

  group('Phase 4 — Responsive, Theme, Scale & Reduced-Motion Matrix', () {
    testWidgets(
      '/home renders without overflow or clipped critical labels across 9 widths, AR/EN, light/dark, 1.0/1.3/2.0x and reduced motion',
      (tester) async {
        final env = await bootEnv(lang: 'ar', initialLocation: '/home');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await env.db.close();
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final configs = [
          (lang: 'ar', theme: ThemeMode.light, scale: 1.0, reduced: false),
          (lang: 'ar', theme: ThemeMode.dark, scale: 1.3, reduced: true),
          (lang: 'ar', theme: ThemeMode.light, scale: 2.0, reduced: true),
          (lang: 'en', theme: ThemeMode.light, scale: 1.0, reduced: false),
          (lang: 'en', theme: ThemeMode.dark, scale: 2.0, reduced: true),
        ];

        for (final cfg in configs) {
          getIt<LocaleCubit>().setLocale(Locale(cfg.lang));
          getIt<ThemeCubit>().setMode(cfg.theme);
          tester.platformDispatcher.textScaleFactorTestValue = cfg.scale;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: cfg.reduced);

          final verbs = cfg.lang == 'ar'
              ? ['بعت', 'قبضت', 'اشتريت', 'دفعت', 'صرفت']
              : ['Sold', 'Collected', 'Bought', 'Paid', 'Spent'];
          final roleText = cfg.lang == 'ar' ? 'مالك المنشأة' : 'Owner';

          for (final width in matrixWidths) {
            final height = width <= 412 ? 640.0 : 900.0;
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = Size(width, height);
            await tester.pumpAndSettle();

            final tag =
                '/home ${width.toInt()}x${height.toInt()} lang=${cfg.lang} theme=${cfg.theme.name} scale=${cfg.scale} reduced=${cfg.reduced}';
            expect(tester.takeException(), isNull, reason: 'Exception at $tag');
            expect(
              find.byKey(const Key('home-shift-status-bar')),
              findsOneWidget,
              reason: 'Missing HomeShiftStatusBar at $tag',
            );

            for (final verb in verbs) {
              final verbFinder = find.text(verb);
              expect(
                verbFinder,
                findsOneWidget,
                reason: 'Missing verb "$verb" at $tag',
              );
              final textWidget = tester.widget<Text>(verbFinder);
              expect(
                textWidget.overflow,
                isNot(TextOverflow.ellipsis),
                reason: 'Verb "$verb" uses ellipsis at $tag',
              );
            }

            if (width >= 800 && cfg.scale <= 1.3) {
              final badgeRole = find.descendant(
                of: find.byType(ActiveStaffBadge),
                matching: find.text(roleText),
              );
              expect(
                badgeRole,
                findsOneWidget,
                reason: 'Missing role "$roleText" at $tag',
              );
              expect(
                tester.widget<Text>(badgeRole).overflow,
                isNot(TextOverflow.ellipsis),
                reason: 'Role "$roleText" uses ellipsis at $tag',
              );
            }
          }
        }
      },
    );

    testWidgets(
      '/pos renders without overflow and keeps permanent labels across 9 widths, AR/EN, light/dark, 1.0/1.3/2.0x and reduced motion',
      (tester) async {
        final env = await bootEnv(lang: 'ar', initialLocation: '/pos');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await env.db.close();
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        final configs = [
          (lang: 'ar', theme: ThemeMode.light, scale: 1.0, reduced: false),
          (lang: 'ar', theme: ThemeMode.dark, scale: 1.3, reduced: true),
          (lang: 'ar', theme: ThemeMode.light, scale: 2.0, reduced: true),
          (lang: 'en', theme: ThemeMode.light, scale: 1.0, reduced: false),
          (lang: 'en', theme: ThemeMode.dark, scale: 2.0, reduced: true),
        ];

        for (final cfg in configs) {
          getIt<LocaleCubit>().setLocale(Locale(cfg.lang));
          getIt<ThemeCubit>().setMode(cfg.theme);
          tester.platformDispatcher.textScaleFactorTestValue = cfg.scale;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: cfg.reduced);

          final scanLabel = cfg.lang == 'ar' ? 'مسح الباركود' : 'Scan barcode';
          final searchLabel = cfg.lang == 'ar' ? 'بحث الأصناف' : 'Search items';

          for (final width in matrixWidths) {
            final height = width <= 412 ? 640.0 : 900.0;
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = Size(width, height);
            await tester.pumpAndSettle();

            final tag =
                '/pos ${width.toInt()}x${height.toInt()} lang=${cfg.lang} theme=${cfg.theme.name} scale=${cfg.scale} reduced=${cfg.reduced}';
            expect(tester.takeException(), isNull, reason: 'Exception at $tag');
            expect(
              find.text(scanLabel),
              findsOneWidget,
              reason: 'Missing scanner label at $tag',
            );
            expect(
              find.textContaining(searchLabel),
              findsOneWidget,
              reason: 'Missing search label at $tag',
            );
          }
        }
      },
    );
  });

  group('Phase 4 — Accessibility Guidelines (Light & Dark)', () {
    for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
      final theme = themeMode == ThemeMode.dark
          ? AppTheme.darkTheme
          : AppTheme.lightTheme;

      testWidgets(
        'labeledTapTargetGuideline passes on /home (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1200, 900);
            final env = await bootEnv(
              lang: 'ar',
              initialLocation: '/home',
              themeMode: themeMode,
            );
            addTearDown(() async {
              await env.db.close();
              tester.view.reset();
            });
            await tester.pumpWidget(const MiniBusinessOSApp());
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'labeledTapTargetGuideline passes on /pos (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1200, 900);
            final env = await bootEnv(
              lang: 'ar',
              initialLocation: '/pos',
              themeMode: themeMode,
            );
            addTearDown(() async {
              await env.db.close();
              tester.view.reset();
            });
            await tester.pumpWidget(const MiniBusinessOSApp());
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'labeledTapTargetGuideline passes on SaleCheckoutDialog (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final env = await bootEnv(
              lang: 'ar',
              initialLocation: '/pos',
              themeMode: themeMode,
            );
            final posCubit = getIt<PosCubit>();
            await posCubit.init();
            posCubit.addToCart(env.product);
            addTearDown(() async {
              await posCubit.close();
              await env.db.close();
              tester.view.reset();
            });
            for (final size in [const Size(1200, 900), const Size(360, 800)]) {
              tester.view.devicePixelRatio = 1.0;
              tester.view.physicalSize = size;
              await tester.pumpWidget(
                AppLocaleScope(
                  locale: const Locale('ar'),
                  child: BlocProvider<PosCubit>.value(
                    value: posCubit,
                    child: MaterialApp(
                      locale: const Locale('ar'),
                      supportedLocales: const [Locale('ar'), Locale('en')],
                      localizationsDelegates:
                          GlobalMaterialLocalizations.delegates,
                      theme: theme,
                      home: const Scaffold(body: SaleCheckoutDialog()),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
                reason: 'SaleCheckoutDialog ${size.width.toInt()}x${size.height.toInt()}',
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'labeledTapTargetGuideline passes on OwnerShellScreen (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final owner = buildOwnerFixture();
            await owner.pulseCubit.loadMetrics();
            await owner.inboxCubit.loadDecisions();
            addTearDown(() async {
              await owner.pulseCubit.close();
              await owner.inboxCubit.close();
              owner.repo.dispose();
              tester.view.reset();
            });
            for (final size in [const Size(1200, 900), const Size(360, 800)]) {
              tester.view.devicePixelRatio = 1.0;
              tester.view.physicalSize = size;
              await tester.pumpWidget(
                AppLocaleScope(
                  locale: const Locale('ar'),
                  child: MaterialApp(
                    locale: const Locale('ar'),
                    supportedLocales: const [Locale('ar'), Locale('en')],
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    theme: theme,
                    home: MultiBlocProvider(
                      providers: [
                        BlocProvider<OwnerPulseCubit>.value(
                          value: owner.pulseCubit,
                        ),
                        BlocProvider<DecisionInboxCubit>.value(
                          value: owner.inboxCubit,
                        ),
                      ],
                      child: const OwnerShellScreen(businessName: 'Hope Store'),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
                reason: 'OwnerShellScreen ${size.width.toInt()}x${size.height.toInt()}',
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'textContrastGuideline passes on HomeShiftStatusBar (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final sampleShift = CashShift(
              id: 'shift-p4',
              merchantId: 'm-1',
              branchId: 'b-1',
              shiftNumber: 1,
              openedAt: DateTime(2026, 12, 29, 9, 0),
              openingCash: const Money(50000),
              createdAt: DateTime(2026, 12, 29, 9, 0),
            );
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1000, 900);
            addTearDown(tester.view.reset);

            for (final shift in [sampleShift, null]) {
              await tester.pumpWidget(
                AppLocaleScope(
                  locale: const Locale('ar'),
                  child: MaterialApp(
                    locale: const Locale('ar'),
                    supportedLocales: const [Locale('ar'), Locale('en')],
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    theme: theme,
                    home: Scaffold(
                      body: Padding(
                        padding: const EdgeInsets.all(16),
                        child: HomeShiftStatusBar(
                          activeShift: shift,
                          isLoading: false,
                          lastRefreshedAt: DateTime(2026, 12, 29, 10, 30),
                          canManageShifts: true,
                          onManageShift: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await expectLater(
                tester,
                meetsGuideline(textContrastGuideline),
                reason: 'HomeShiftStatusBar shiftOpen=${shift != null}',
              );
            }
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'textContrastGuideline passes on HomeCoreActions (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1000, 900);
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              AppLocaleScope(
                locale: const Locale('ar'),
                child: MaterialApp(
                  locale: const Locale('ar'),
                  supportedLocales: const [Locale('ar'), Locale('en')],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  theme: theme,
                  home: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: HomeCoreActions(
                        canCreateSale: true,
                        canRecordReceipt: true,
                        canCreatePurchase: true,
                        canRecordDisbursement: true,
                        canCreateExpense: true,
                        onSell: () {},
                        onCollect: () {},
                        onBuy: () {},
                        onPay: () {},
                        onSpend: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'textContrastGuideline passes on DataFreshnessBadge (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1000, 900);
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              AppLocaleScope(
                locale: const Locale('ar'),
                child: MaterialApp(
                  locale: const Locale('ar'),
                  supportedLocales: const [Locale('ar'), Locale('en')],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  theme: theme,
                  home: Scaffold(
                    body: Center(
                      child: DataFreshnessBadge(
                        freshness: DataFreshness.now(),
                        onRefresh: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        },
      );

      testWidgets(
        'textContrastGuideline passes on SaleCheckoutDialog (${themeMode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(1000, 900);
            final posEnv = await bootEnv(
              lang: 'ar',
              initialLocation: '/pos',
              themeMode: themeMode,
            );
            final posCubit = getIt<PosCubit>();
            await posCubit.init();
            posCubit.addToCart(posEnv.product);
            addTearDown(() async {
              await posCubit.close();
              await posEnv.db.close();
              tester.view.reset();
            });
            await tester.pumpWidget(
              AppLocaleScope(
                locale: const Locale('ar'),
                child: BlocProvider<PosCubit>.value(
                  value: posCubit,
                  child: MaterialApp(
                    locale: const Locale('ar'),
                    supportedLocales: const [Locale('ar'), Locale('en')],
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    theme: theme,
                    home: const Scaffold(body: SaleCheckoutDialog()),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          } finally {
            handle.dispose();
          }
        },
      );
    }
  });

  group('Phase 4 — Checkout Escape Safety & Duplicate-Posting Guard', () {
    testWidgets(
      'Escape dismisses checkout preserving cart; double-tap confirm posts exactly one sale',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1200, 900);
        addTearDown(tester.view.reset);

        final env = await bootEnv(lang: 'ar', initialLocation: '/pos');
        addTearDown(env.db.close);

        await tester.pumpWidget(const MiniBusinessOSApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Linen Thread'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('دفع وإنهاء الفاتورة'));
        await tester.pumpAndSettle();
        expect(find.byType(SaleCheckoutDialog), findsOneWidget);

        // Escape dismisses dialog without posting and preserves cart item.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(SaleCheckoutDialog), findsNothing);
        expect(await env.db.select(env.db.sales).get(), isEmpty);
        expect(find.text('دفع وإنهاء الفاتورة'), findsOneWidget);

        // Re-open checkout and tap Confirm twice back-to-back.
        await tester.tap(find.text('دفع وإنهاء الفاتورة'));
        await tester.pumpAndSettle();
        final confirm = find.text('إتمام الدفع وتسجيل الفاتورة');
        expect(confirm, findsOneWidget);
        await tester.tap(confirm);
        await tester.tap(confirm, warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(find.text('تم إتمام البيع بنجاح!'), findsOneWidget);
        final sales = await env.db.select(env.db.sales).get();
        expect(sales.length, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
