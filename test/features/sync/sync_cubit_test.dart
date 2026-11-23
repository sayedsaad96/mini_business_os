import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_cubit.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_state.dart';
import 'package:uuid/uuid.dart';

import '../../support/mock_cloud_sync_client.dart';

void main() {
  late AppDatabase db;
  late MockCloudSyncClient cloudClient;
  late ConnectivityService connectivityService;
  late SyncRepositoryImpl syncRepo;
  late SyncCubit cubit;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final branchId = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cloudClient = MockCloudSyncClient();
    connectivityService = ConnectivityService(autoStart: false);
    connectivityService.setMockStatus(true);

    syncRepo = SyncRepositoryImpl(db, cloudClient, connectivityService);

    cubit = SyncCubit(
      syncRepository: syncRepo,
      connectivityService: connectivityService,
      merchantId: merchantId,
      branchId: branchId,
    );
  });

  tearDown(() async {
    await cubit.close();
    connectivityService.dispose();
    await db.close();
  });

  group('SyncCubit Unit Tests', () {
    test('initial state has default values', () {
      expect(cubit.state.status, equals(SyncStatus.initial));
      expect(cubit.state.isOnline, isTrue);
      expect(cubit.state.pendingCount, equals(0));
      expect(cubit.state.isSyncing, isFalse);
      expect(cubit.state.hasPendingEvents, isFalse);
      expect(cubit.state.hasError, isFalse);
    });

    test('updates isOnline when connectivity changes', () async {
      connectivityService.setMockStatus(false);
      await pumpEventQueue();

      expect(cubit.state.isOnline, isFalse);

      connectivityService.setMockStatus(true);
      await pumpEventQueue();

      expect(cubit.state.isOnline, isTrue);
    });

    test('updates pendingCount as outbox events are enqueued', () async {
      await syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 's-1',
        operation: 'insert',
        payload: {'id': 's-1'},
      );

      // Allow stream subscription to receive event
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.pendingCount, equals(1));
      expect(cubit.state.hasPendingEvents, isTrue);
    });

    test('sync() emits syncing then success on successful sync', () async {
      await syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 's-1',
        operation: 'insert',
        payload: {'id': 's-1'},
      );

      await Future.delayed(const Duration(milliseconds: 20));

      await cubit.sync();

      expect(cubit.state.status, equals(SyncStatus.success));
      expect(cubit.state.lastSyncedAt, isNotNull);
      expect(cubit.state.lastSessionResult, isNotNull);
      expect(cubit.state.lastSessionResult?.pushedCount, equals(1));
      expect(cubit.state.pendingCount, equals(0));
    });

    test('sync() emits error when offline', () async {
      cloudClient.isConnected = false;
      connectivityService.setMockStatus(false);

      await cubit.sync();

      expect(cubit.state.status, equals(SyncStatus.error));
      expect(cubit.state.isOnline, isFalse);
      expect(cubit.state.hasError, isTrue);
      expect(cubit.state.lastError, isNotNull);
    });

    test('retryFailed() resets failed events and runs sync', () async {
      await syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 's-fail',
        operation: 'insert',
        payload: {'id': 's-fail'},
      );

      // Pre-set outbox event to failed
      await (db.update(db.syncOutbox)..where((tbl) => tbl.merchantId.equals(merchantId))).write(
        const SyncOutboxCompanion(
          status: Value('failed'),
          retryCount: Value(5),
          lastError: Value('Timeout'),
        ),
      );

      await cubit.retryFailed();

      expect(cubit.state.status, equals(SyncStatus.success));
      expect(cubit.state.lastSessionResult?.pushedCount, equals(1));
    });
  });
}
