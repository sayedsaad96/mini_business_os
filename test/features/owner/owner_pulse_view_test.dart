import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/data_freshness_badge.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_branches_view.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_pulse_view.dart';

import 'owner_cubits_test.dart';

void main() {
  group('DataFreshnessBadge Widget Tests', () {
    testWidgets('renders "محدث الآن" when freshness is live', (tester) async {
      final freshness = DataFreshness.now();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DataFreshnessBadge(freshness: freshness)),
        ),
      );

      expect(find.text('محدث الآن'), findsOneWidget);
    });

    testWidgets('renders offline text when offline', (tester) async {
      final freshness = DataFreshness.offline();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DataFreshnessBadge(freshness: freshness)),
        ),
      );

      expect(find.text('الفرع غير متصل'), findsOneWidget);
    });

    testWidgets('triggers onRefresh callback when refresh icon is tapped', (
      tester,
    ) async {
      bool refreshed = false;
      final freshness = DataFreshness.now();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataFreshnessBadge(
              freshness: freshness,
              onRefresh: () => refreshed = true,
            ),
          ),
        ),
      );

      final refreshBtn = find.byKey(const Key('refresh_badge_btn'));
      expect(refreshBtn, findsOneWidget);
      await tester.tap(refreshBtn);
      await tester.pump();

      expect(refreshed, isTrue);
    });

    testWidgets('shows loading spinner when isRefreshing is true', (
      tester,
    ) async {
      final freshness = DataFreshness.now();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataFreshnessBadge(freshness: freshness, isRefreshing: true),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('OwnerPulseView Widget Tests', () {
    late MockOwnerRemoteRepository mockRepo;
    late OwnerPulseCubit cubit;

    final sampleBranches = [
      const BranchPulseSummary(
        branchId: 'b-1',
        branchName: 'الفرع الرئيسي',
        salesToday: 150000,
        salesCountToday: 12,
        activeCashierName: 'أحمد',
        hasActiveShift: true,
        pendingApprovalsCount: 2,
        isOnline: true,
      ),
      const BranchPulseSummary(
        branchId: 'b-2',
        branchName: 'فرع المعادي',
        salesToday: 50000,
        salesCountToday: 4,
        hasActiveShift: false,
        pendingApprovalsCount: 0,
        isOnline: true,
      ),
    ];

    final sampleMetrics = OwnerPulseMetrics(
      totalSalesToday: 200000, // 2,000.00 EGP
      salesCountToday: 16,
      totalCollectionsToday: 180000, // 1,800.00 EGP
      totalExpensesToday: 30000, // 300.00 EGP
      totalReceivables: 450000, // 4,500.00 EGP
      totalPayables: 250000, // 2,500.00 EGP
      totalCashInDrawers: 150000, // 1,500.00 EGP
      branchSummaries: sampleBranches,
      freshness: DataFreshness.now(),
    );

    setUp(() {
      mockRepo = MockOwnerRemoteRepository();
      mockRepo.metricsToReturn = sampleMetrics;
      cubit = OwnerPulseCubit(repository: mockRepo, merchantId: 'm-1');
    });

    tearDown(() {
      cubit.close();
      mockRepo.dispose();
    });

    testWidgets('renders loading state when initial or loading without data', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<OwnerPulseCubit>.value(
              value: cubit,
              child: const OwnerPulseView(),
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets(
      'renders hero sales card and merchant metrics cards in Arabic',
      (tester) async {
        await cubit.loadMetrics();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BlocProvider<OwnerPulseCubit>.value(
                value: cubit,
                child: const OwnerPulseView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Big sales card
        expect(find.text('مبيعات اليوم'), findsOneWidget);
        expect(find.textContaining('2000.00'), findsOneWidget);

        // Merchant language cards
        expect(find.text('المقبوض'), findsOneWidget);
        expect(find.textContaining('1800.00'), findsOneWidget);

        expect(find.text('ليا'), findsOneWidget);
        expect(find.textContaining('4500.00'), findsOneWidget);

        expect(find.text('عليا'), findsOneWidget);
        expect(find.textContaining('2500.00'), findsOneWidget);

        expect(find.text('نقدية الأدراج المتوقعة'), findsOneWidget);
        expect(find.textContaining('1500.00'), findsOneWidget);
      },
    );

    testWidgets('shows warning banner when any branch is stale or incomplete', (
      tester,
    ) async {
      mockRepo.metricsToReturn = OwnerPulseMetrics(
        totalSalesToday: 10000,
        salesCountToday: 1,
        totalCollectionsToday: 10000,
        totalExpensesToday: 0,
        totalReceivables: 0,
        totalPayables: 0,
        totalCashInDrawers: 5000,
        branchSummaries: [
          BranchPulseSummary(
            branchId: 'b-stale',
            branchName: 'فرع الإسكندرية',
            salesToday: 10000,
            salesCountToday: 1,
            freshness: DataFreshness.stale(
              lastSyncedAt: DateTime.now().subtract(const Duration(hours: 2)),
            ),
          ),
        ],
        freshness: DataFreshness.stale(),
      );
      await cubit.loadMetrics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<OwnerPulseCubit>.value(
              value: cubit,
              child: const OwnerPulseView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stale-branches-warning')), findsOneWidget);
      expect(
        find.text('بيانات قديمة أو ناقصة من: فرع الإسكندرية'),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders "محتاج انتباهك" alert banner when pending approvals exist',
      (tester) async {
        await cubit.loadMetrics();

        bool navigatedToDecisions = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BlocProvider<OwnerPulseCubit>.value(
                value: cubit,
                child: OwnerPulseView(
                  onTapDecisions: () => navigatedToDecisions = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('محتاج انتباهك'), findsOneWidget);
        expect(find.textContaining('2 قرارات بانتظار موافقتك'), findsOneWidget);

        // Tap alert action
        final actionBtn = find.text('عرض القرارات');
        expect(actionBtn, findsOneWidget);
        await tester.tap(actionBtn);
        await tester.pump();

        expect(navigatedToDecisions, isTrue);
      },
    );

    testWidgets('allows switching branch via branch filter chips', (
      tester,
    ) async {
      await cubit.loadMetrics();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<OwnerPulseCubit>.value(
              value: cubit,
              child: const OwnerPulseView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('كل الفروع'), findsOneWidget);
      expect(find.text('الفرع الرئيسي'), findsOneWidget);
      expect(find.text('فرع المعادي'), findsOneWidget);

      // Tap 'فرع المعادي'
      await tester.tap(find.text('فرع المعادي'));
      await tester.pumpAndSettle();

      expect(cubit.state.selectedBranchId, equals('b-2'));
    });
  });

  testWidgets('local data shows unknown branch connectivity', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Column(
              children: [
                DataFreshnessBadge(freshness: DataFreshness.local()),
                Expanded(
                  child: OwnerBranchesView(
                    branches: [
                      BranchPulseSummary(
                        branchId: 'local',
                        branchName: 'فرع محلي',
                        salesToday: 10000,
                        salesCountToday: 1,
                        isLocalOnly: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('بيانات محلية'), findsNWidgets(2));
    expect(find.text('حالة الاتصال غير معروفة'), findsOneWidget);
    expect(find.text('متصل'), findsNothing);
    expect(find.text('غير متصل'), findsNothing);
    expect(find.text('محدث الآن'), findsNothing);
  });

  group('OwnerBranchesView Widget Tests', () {
    final sampleBranches = [
      const BranchPulseSummary(
        branchId: 'b-1',
        branchName: 'الفرع الرئيسي',
        salesToday: 150000,
        salesCountToday: 12,
        activeCashierName: 'أحمد سعيد',
        hasActiveShift: true,
        pendingApprovalsCount: 2,
        isOnline: true,
      ),
      const BranchPulseSummary(
        branchId: 'b-2',
        branchName: 'فرع المعادي',
        salesToday: 50000,
        salesCountToday: 4,
        hasActiveShift: false,
        pendingApprovalsCount: 0,
        isOnline: false,
      ),
    ];

    testWidgets('renders branch list with status, sales, and shift info', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OwnerBranchesView(branches: sampleBranches)),
        ),
      );

      expect(find.text('الفرع الرئيسي'), findsOneWidget);
      expect(find.text('فرع المعادي'), findsOneWidget);

      // Active cashier and shift status
      expect(find.textContaining('أحمد سعيد'), findsOneWidget);
      expect(find.textContaining('لا توجد وردية نشطة'), findsOneWidget);

      // Online vs Offline
      expect(find.text('متصل'), findsOneWidget);
      expect(find.text('غير متصل'), findsOneWidget);

      // Sales
      expect(find.text('1500.00 ج.م'), findsOneWidget);
      expect(find.text('500.00 ج.م'), findsOneWidget);

      // Pending decisions badge on branch 1
      expect(find.textContaining('2 طلبات بانتظار الموافقة'), findsOneWidget);
    });
  });
}
