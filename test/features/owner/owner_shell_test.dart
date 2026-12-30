import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/app_mode_switcher.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_shell_screen.dart';

import 'owner_cubits_test.dart';

void main() {
  group('AppModeSwitcher Widget Tests', () {
    testWidgets('renders "وضع المالك" in POS mode and triggers toggle on tap', (tester) async {
      bool toggled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                AppModeSwitcher(
                  isOwnerMode: false,
                  onToggle: () => toggled = true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('وضع المالك'), findsOneWidget);

      await tester.tap(find.byKey(const Key('app_mode_switcher_btn')));
      await tester.pump();

      expect(toggled, isTrue);
    });

    testWidgets('renders "نقطة البيع (الكاشير)" in Owner mode', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                AppModeSwitcher(
                  isOwnerMode: true,
                  onToggle: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('نقطة البيع (الكاشير)'), findsOneWidget);
    });
  });

  group('OwnerShellScreen Widget Tests', () {
    late MockOwnerRemoteRepository mockRepo;
    late OwnerPulseCubit pulseCubit;
    late DecisionInboxCubit inboxCubit;

    final sampleBranches = [
      const BranchPulseSummary(
        branchId: 'b-1',
        branchName: 'الفرع الرئيسي',
        salesToday: 150000,
        salesCountToday: 12,
        activeCashierName: 'أحمد',
        hasActiveShift: true,
        pendingApprovalsCount: 1,
        isOnline: true,
      ),
    ];

    final sampleMetrics = OwnerPulseMetrics(
      totalSalesToday: 150000,
      salesCountToday: 12,
      totalCollectionsToday: 120000,
      totalExpensesToday: 20000,
      totalReceivables: 300000,
      totalPayables: 100000,
      totalCashInDrawers: 80000,
      branchSummaries: sampleBranches,
      freshness: DataFreshness.now(),
    );

    final samplePending = [
      DecisionItem(
        id: 'dec-1',
        branchId: 'b-1',
        branchName: 'الفرع الرئيسي',
        requesterId: 'u-1',
        requesterName: 'علي الكاشير',
        category: DecisionCategory.discountOverride,
        title: 'طلب خصم على فاتورة',
        description: 'طلب خصم 10%',
        requestedValue: 1000,
        thresholdLimit: 0,
        createdAt: DateTime.now(),
      ),
    ];

    setUp(() {
      mockRepo = MockOwnerRemoteRepository();
      mockRepo.metricsToReturn = sampleMetrics;
      mockRepo.pendingDecisions = samplePending;

      pulseCubit = OwnerPulseCubit(
        repository: mockRepo,
        merchantId: 'm-1',
      );
      inboxCubit = DecisionInboxCubit(
        repository: mockRepo,
        merchantId: 'm-1',
      );
    });

    tearDown(() {
      pulseCubit.close();
      inboxCubit.close();
      mockRepo.dispose();
    });

    testWidgets('renders mobile shell with BottomNavigationBar and switches tabs', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await pulseCubit.loadMetrics();
      await inboxCubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<OwnerPulseCubit>.value(value: pulseCubit),
              BlocProvider<DecisionInboxCubit>.value(value: inboxCubit),
            ],
            child: const OwnerShellScreen(
              businessName: 'متجر الأمل',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify AppBar
      expect(find.textContaining('متجر الأمل'), findsOneWidget);
      expect(find.byKey(const Key('app_mode_switcher_btn')), findsOneWidget);
      expect(find.text('محدث الآن'), findsOneWidget);

      // Verify BottomNavigationBar
      expect(find.byType(BottomNavigationBar), findsOneWidget);
      expect(find.text('نبض المالك'), findsOneWidget);
      expect(find.text('مركز القرارات'), findsOneWidget);
      expect(find.text('الفروع'), findsOneWidget);

      // Initial tab is Pulse View (Tab 0)
      expect(find.text('مبيعات اليوم'), findsOneWidget);

      // Switch to Tab 1 (Decision Inbox)
      await tester.tap(find.text('مركز القرارات'));
      await tester.pumpAndSettle();

      expect(find.text('بانتظار القرار'), findsOneWidget);
      expect(find.text('طلب خصم على فاتورة'), findsOneWidget);

      // Switch to Tab 2 (Branches)
      await tester.tap(find.text('الفروع'));
      await tester.pumpAndSettle();

      expect(find.text('الفرع الرئيسي'), findsOneWidget);
      expect(find.text('متصل'), findsOneWidget);
    });

    testWidgets('renders desktop shell with NavigationRail on wide screen', (tester) async {
      await pulseCubit.loadMetrics();
      await inboxCubit.loadDecisions();

      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<OwnerPulseCubit>.value(value: pulseCubit),
              BlocProvider<DecisionInboxCubit>.value(value: inboxCubit),
            ],
            child: const OwnerShellScreen(
              businessName: 'متجر الأمل',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsNothing);
    });

    testWidgets('owner-only device hides mode switcher and shows owner device badge', (tester) async {
      await pulseCubit.loadMetrics();
      await inboxCubit.loadDecisions();

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<OwnerPulseCubit>.value(value: pulseCubit),
              BlocProvider<DecisionInboxCubit>.value(value: inboxCubit),
            ],
            child: const OwnerShellScreen(
              businessName: 'متجر الأمل',
              isOwnerOnlyDevice: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('app_mode_switcher_btn')), findsNothing);
      expect(find.byKey(const Key('owner-device-mode-badge')), findsOneWidget);
    });
  });
}
