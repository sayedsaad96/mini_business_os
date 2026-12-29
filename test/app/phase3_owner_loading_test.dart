import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/core/design/app_colors.dart';
import 'package:mini_business_os/core/ui/loading_view.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/data_freshness_badge.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_pin_confirm_dialog.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_shell_screen.dart';

import '../features/owner/owner_cubits_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 — OwnerShellScreen freshness & branch scope', () {
    late MockOwnerRemoteRepository mockRepo;
    late OwnerPulseCubit pulseCubit;
    late DecisionInboxCubit inboxCubit;

    final branches = [
      const BranchPulseSummary(
        branchId: 'b-1',
        branchName: 'Main Branch',
        salesToday: 150000,
        salesCountToday: 12,
        activeCashierName: 'Ali',
        hasActiveShift: true,
        pendingApprovalsCount: 1,
        isOnline: true,
      ),
      const BranchPulseSummary(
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

    setUp(() {
      mockRepo = MockOwnerRemoteRepository();
      mockRepo.metricsToReturn = OwnerPulseMetrics(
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
      mockRepo.pendingDecisions = [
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
      pulseCubit = OwnerPulseCubit(repository: mockRepo, merchantId: 'm-1');
      inboxCubit = DecisionInboxCubit(repository: mockRepo, merchantId: 'm-1');
    });

    tearDown(() {
      pulseCubit.close();
      inboxCubit.close();
      mockRepo.dispose();
    });

    testWidgets(
      'keeps DataFreshnessBadge visible at 320px and 360px and avoids duplication at 400px',
      (tester) async {
        addTearDown(tester.view.reset);
        await pulseCubit.loadMetrics();
        await inboxCubit.loadDecisions();

        for (final size in [const Size(320, 640), const Size(360, 800)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: MultiBlocProvider(
                providers: [
                  BlocProvider<OwnerPulseCubit>.value(value: pulseCubit),
                  BlocProvider<DecisionInboxCubit>.value(value: inboxCubit),
                ],
                child: const OwnerShellScreen(businessName: 'Hope Store'),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('owner-context-bar')), findsOneWidget);
          expect(find.byType(DataFreshnessBadge), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        // At 400px, badge moves back to AppBar without duplicating in context bar.
        tester.view.physicalSize = const Size(400, 800);
        await tester.pumpAndSettle();
        expect(find.byType(DataFreshnessBadge), findsOneWidget);
        expect(find.byKey(const Key('owner-context-bar')), findsNothing);
      },
    );

    testWidgets(
      'pins selected branch scope across Owner tabs and clears back to All Branches',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await pulseCubit.loadMetrics();
        await inboxCubit.loadDecisions();
        pulseCubit.selectBranch('b-2');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MultiBlocProvider(
              providers: [
                BlocProvider<OwnerPulseCubit>.value(value: pulseCubit),
                BlocProvider<DecisionInboxCubit>.value(value: inboxCubit),
              ],
              child: const OwnerShellScreen(businessName: 'Hope Store'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('owner-active-branch-scope')), findsOneWidget);
        expect(find.textContaining('Second Branch'), findsWidgets);

        // Switch to Decision Inbox tab and confirm scope pill stays pinned
        await tester.tap(find.text('مركز القرارات'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner-active-branch-scope')), findsOneWidget);

        // Switch to Branches tab and confirm scope pill stays pinned
        await tester.tap(find.text('الفروع'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner-active-branch-scope')), findsOneWidget);

        // Clear branch scope
        await tester.tap(find.byKey(const Key('owner-clear-branch-scope')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('owner-active-branch-scope')), findsNothing);
      },
    );

    testWidgets('DataFreshnessBadge uses onContainer contrast in light and dark', (
      tester,
    ) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: DataFreshnessBadge(
                freshness: DataFreshness.now(),
                onRefresh: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final expected = theme.extension<AppSemanticColors>()!.successOnContainer;
        final text = tester.widget<Text>(find.byType(Text).first);
        expect(text.style?.color, expected);
      }
    });
  });

  group('Phase 3 — OwnerPinConfirmDialog keyboard & 320px accessibility', () {
    testWidgets(
      'fits 320x640, passes labeledTapTargetGuideline, accepts hardware digits & Escape',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final handle = tester.ensureSemantics();
        try {
          String? pinResult = 'sentinel';
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () async {
                      pinResult = await showOwnerPinConfirmDialog(
                        context,
                        title: 'Confirm Owner PIN',
                      );
                    },
                    child: const Text('Open PIN'),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open PIN'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          // Test hardware Escape
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(pinResult, isNull);

          // Re-open and enter 1-2-3-4 via hardware keyboard
          await tester.tap(find.text('Open PIN'));
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
          await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
          await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
          await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expect(pinResult, '1234');
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Phase 3 — LoadingView semantics, reduced motion & revealDelay', () {
    testWidgets(
      'exposes single loading announcement and cancels revealDelay cleanly on dispose',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Scaffold(
                body: LoadingView(
                  items: 3,
                  revealDelay: Duration(milliseconds: 250),
                ),
              ),
            ),
          );

          final node = tester.getSemantics(find.byType(LoadingView));
          expect(node.label, anyOf('جارٍ تحميل البيانات', 'Loading data'));
          expect(node.flagsCollection.isLiveRegion, isTrue);

          // Disposing before revealDelay expires must leave no pending timers.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();

          // Now verify skeleton appears after revealDelay passes.
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: const Scaffold(
                body: LoadingView(
                  items: 2,
                  revealDelay: Duration(milliseconds: 250),
                ),
              ),
            ),
          );
          expect(find.byType(SkeletonBox), findsNothing);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(SkeletonBox), findsWidgets);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
