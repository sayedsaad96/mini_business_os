import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/repositories/sync_repository.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_cubit.dart';
import 'package:mini_business_os/features/sync/presentation/cubit/sync_state.dart';

class ControlledConnectivity extends ConnectivityService {
  ControlledConnectivity() : super(autoStart: false);
  final check = Completer<bool>();
  final changes = StreamController<bool>.broadcast();
  @override
  Future<bool> checkOnline() => check.future;
  @override
  Stream<bool> get onConnectivityChanged => changes.stream;
  @override
  void dispose() {
    changes.close();
    super.dispose();
  }
}

class ControlledRepository implements SyncRepository {
  SyncSessionResult? result;
  final count = Completer<int>();
  bool delayCount = false;
  final reset = Completer<void>();
  int syncCalls = 0;
  bool? lastForce;
  @override
  Future<void> retryFailedEvents(String merchantId, {String? branchId}) =>
      reset.future;
  @override
  Stream<int> watchPendingEventsCount(String merchantId, {String? branchId}) =>
      const Stream.empty();
  @override
  Future<int> getPendingEventsCount(String merchantId, {String? branchId}) =>
      delayCount ? count.future : Future.value(0);
  @override
  Future<SyncSessionResult> syncAll({
    required String merchantId,
    String? branchId,
    bool force = false,
  }) async {
    syncCalls++;
    lastForce = force;
    return result!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ControlledConnectivity connectivity;
  late ControlledRepository repository;
  late SyncCubit cubit;
  setUp(() {
    connectivity = ControlledConnectivity();
    repository = ControlledRepository();
    cubit = SyncCubit(
      syncRepository: repository,
      connectivityService: connectivity,
      merchantId: 'm',
    );
  });
  tearDown(() async {
    if (!cubit.isClosed) await cubit.close();
    connectivity.dispose();
  });

  test('newer connectivity stream update wins over initial check', () async {
    connectivity.changes.add(false);
    await pumpEventQueue();
    connectivity.check.complete(true);
    await pumpEventQueue();
    expect(cubit.state.isOnline, isFalse);
  });

  test(
    'partial push is an error and does not record successful sync',
    () async {
      repository.result = SyncSessionResult(
        pushedCount: 1,
        failedPushCount: 1,
        pulledCount: 0,
        isConnected: true,
        timestamp: DateTime(2025),
      );
      await cubit.sync();
      expect(cubit.state.status, SyncStatus.error);
      expect(cubit.state.lastSyncedAt, isNull);
      expect(cubit.state.lastError, isNotNull);
    },
  );

  test('retry reserves the sync operation while failed events reset', () async {
    repository.result = SyncSessionResult(
      pushedCount: 0,
      failedPushCount: 0,
      pulledCount: 0,
      isConnected: true,
      timestamp: DateTime(2025),
    );
    final retry = cubit.retryFailed();
    await cubit.sync();
    expect(repository.syncCalls, 0);
    repository.reset.complete();
    await retry;
    expect(repository.syncCalls, 1);
    expect(repository.lastForce, isTrue);
  });
  test('closing during pending count lookup does not emit afterward', () async {
    repository.result = SyncSessionResult(
      pushedCount: 0,
      failedPushCount: 0,
      pulledCount: 0,
      isConnected: true,
      timestamp: DateTime(2025),
    );
    repository.delayCount = true;
    final operation = cubit.sync();
    await pumpEventQueue();
    await cubit.close();
    repository.count.complete(0);
    await operation;
  });
}
