import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';

class MockCloudSyncClient implements CloudSyncClient {
  bool isConnected = true;
  bool shouldFailAllPushes = false;
  Set<String> failEventIds = {};
  String failureErrorMessage = 'Simulated cloud server failure';

  final List<SyncEvent> receivedEvents = [];
  final List<SyncRemoteUpdate> pendingRemoteUpdates = [];

  @override
  Future<bool> checkConnection() async {
    return isConnected;
  }

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    if (!isConnected) {
      throw Exception('Network unreachable: No active internet connection');
    }

    if (shouldFailAllPushes) {
      final errors = <String, String>{};
      for (final e in events) {
        errors[e.id] = failureErrorMessage;
      }
      return SyncPushResult(
        successfulEventIds: const [],
        failedEventErrors: errors,
      );
    }

    final successfulIds = <String>[];
    final failedErrors = <String, String>{};

    for (final event in events) {
      if (failEventIds.contains(event.id)) {
        failedErrors[event.id] =
            'Item-specific cloud sync error: ${event.entityId}';
      } else {
        // Idempotent upsert simulation: if already received, update it
        receivedEvents.removeWhere((e) => e.id == event.id);
        receivedEvents.add(event);
        successfulIds.add(event.id);
      }
    }

    return SyncPushResult(
      successfulEventIds: successfulIds,
      failedEventErrors: failedErrors,
    );
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    if (!isConnected) {
      throw Exception('Network unreachable');
    }

    return SyncDelta(
      updates: scope == SyncScope.control
          ? List<SyncRemoteUpdate>.of(pendingRemoteUpdates)
          : const [],
      nextCursor: scope == SyncScope.control
          ? 'mock-cursor'
          : 'mock-posting-cursor',
    );
  }

  void reset() {
    isConnected = true;
    shouldFailAllPushes = false;
    failEventIds.clear();
    receivedEvents.clear();
    pendingRemoteUpdates.clear();
  }
}
