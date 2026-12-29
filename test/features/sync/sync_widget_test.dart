import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/design/app_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/repositories/sync_repository.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_cubit.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_state.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/sync_status_badge.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/sync_status_sheet.dart';
import 'package:uuid/uuid.dart';

import '../../support/staff_pin_fixture.dart';

class TestSyncCubit extends SyncCubit {
  TestSyncCubit({
    required super.syncRepository,
    required super.connectivityService,
    required super.merchantId,
    super.branchId,
  });

  void emitState(SyncState state) => emit(state);
}

void main() {
  late AppDatabase db;
  late ConnectivityService connectivityService;
  late SyncRepositoryImpl syncRepo;
  late TestSyncCubit cubit;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final branchId = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    connectivityService = getIt<ConnectivityService>();
    connectivityService.setMockStatus(true);
    syncRepo = getIt<SyncRepository>() as SyncRepositoryImpl;

    cubit = TestSyncCubit(
      syncRepository: syncRepo,
      connectivityService: connectivityService,
      merchantId: merchantId,
      branchId: branchId,
    );
  });

  tearDown(() async {
    if (!cubit.isClosed) await cubit.close();
    connectivityService.dispose();
    await db.close();
  });

  Widget buildTestWidget({Stream<List<SyncEvent>>? outboxStream}) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          actions: [
            SyncStatusBadge(
              merchantId: merchantId,
              branchId: branchId,
              cubit: cubit,
              outboxEventsStream: outboxStream,
            ),
          ],
        ),
        body: const Center(child: Text('Home')),
      ),
    );
  }

  group('SyncStatusBadge & SyncStatusSheet Widget Tests', () {
    testWidgets('renders "متزامن" when state is healthy synced', (
      tester,
    ) async {
      cubit.emitState(
        SyncState(
          lastSyncedAt: DateTime(2025),
          status: SyncStatus.success,
          isOnline: true,
          pendingCount: 0,
        ),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('متزامن'), findsOneWidget);
      expect(find.byIcon(AppIcons.success), findsOneWidget);
    });

    testWidgets('initial state does not claim a completed sync', (
      tester,
    ) async {
      cubit.emitState(const SyncState());
      await tester.pumpWidget(buildTestWidget());
      await tester.pump();
      expect(find.text('لم تتم المزامنة'), findsOneWidget);
      expect(find.text('متزامن'), findsNothing);
    });
    testWidgets('renders pending count badge when pending events exist', (
      tester,
    ) async {
      cubit.emitState(const SyncState(isOnline: true, pendingCount: 3));

      await tester.pumpWidget(buildTestWidget());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('3 معلق'), findsOneWidget);
      expect(find.byIcon(AppIcons.sync), findsOneWidget);
    });

    testWidgets('renders "مزامنة..." when state is syncing', (tester) async {
      cubit.emitState(
        const SyncState(
          status: SyncStatus.syncing,
          isOnline: true,
          pendingCount: 1,
        ),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('مزامنة...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders "خطأ مزامنة" when state has error', (tester) async {
      cubit.emitState(
        const SyncState(
          status: SyncStatus.error,
          lastError: 'تعذر الاتصال بالسيرفر',
          pendingCount: 0,
        ),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('خطأ مزامنة'), findsOneWidget);
      expect(find.byIcon(AppIcons.warning), findsOneWidget);
    });

    testWidgets('closing the owner removes only the sync sheet', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestWidget(outboxStream: Stream.value(<SyncEvent>[])),
      );
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final context = tester.element(find.byType(SyncStatusSheet));
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('Other dialog')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() => cubit.close());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Other dialog'), findsOneWidget);
      Navigator.of(tester.element(find.text('Other dialog'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SyncStatusSheet), findsNothing);
    });
    testWidgets('tapping badge opens SyncStatusSheet bottom sheet', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      cubit.emitState(const SyncState(isOnline: true, pendingCount: 2));

      await tester.pumpWidget(
        buildTestWidget(outboxStream: Stream.value(<SyncEvent>[])),
      );
      await tester.pump();

      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SyncStatusSheet), findsOneWidget);
      expect(find.text('المزامنة السحابية وقائمة الانتظار'), findsOneWidget);
      expect(find.text('مزامنة الآن'), findsOneWidget);
      expect(find.text('أحداث بانتظار الإرسال'), findsOneWidget);

      // Dismiss sheet cleanly
      Navigator.of(tester.element(find.byType(SyncStatusSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets(
      'pending events from a revoked employee show the owner review mark and '
      'their revocation window',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        cubit.emitState(const SyncState(isOnline: true, pendingCount: 2));
        final revokedAt = DateTime.utc(2026, 12, 24, 9, 15);
        final events = [
          SyncEvent(
            id: 'e1',
            merchantId: merchantId,
            branchId: branchId,
            entityType: 'sale',
            entityId: 'sale-1',
            operation: 'insert',
            payload: const {},
            createdAt: DateTime.utc(2026, 12, 24, 8),
            actorId: 'staff-1',
            revocationWindow: revokedAt,
            windowNote: 'لقطة موثقة قبل الإلغاء',
          ),
          SyncEvent(
            id: 'e2',
            merchantId: merchantId,
            branchId: branchId,
            entityType: 'sale',
            entityId: 'sale-2',
            operation: 'insert',
            payload: const {},
            createdAt: DateTime.utc(2026, 12, 24, 8, 10),
            actorId: 'staff-1',
            revocationWindow: revokedAt,
            windowUncertain: true,
            windowNote: 'فترة غير مؤكدة',
          ),
        ];

        await tester.pumpWidget(
          buildTestWidget(outboxStream: Stream.value(events)),
        );
        await tester.pump();
        await tester.tap(find.byType(SyncStatusBadge));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(SyncStatusSheet), findsOneWidget);
        expect(find.text('يحتاج مراجعة المالك'), findsNWidgets(2));
        expect(
          find.textContaining('أثر فترة الإلغاء: مؤكد'),
          findsOneWidget,
        );
        expect(
          find.textContaining('أثر فترة الإلغاء: غير مؤكد'),
          findsOneWidget,
        );
        expect(
          find.textContaining('لقطة موثقة قبل الإلغاء'),
          findsOneWidget,
        );
        expect(find.textContaining('فترة غير مؤكدة'), findsOneWidget);

        Navigator.of(tester.element(find.byType(SyncStatusSheet))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  });
}
