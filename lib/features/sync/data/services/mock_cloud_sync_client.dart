import '../../domain/models/sync_event.dart';
import '../../domain/models/sync_remote_update.dart';
import '../../domain/models/sync_result.dart';
import '../../domain/services/cloud_sync_client.dart';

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
        failedErrors[event.id] = 'Item-specific cloud sync error: ${event.entityId}';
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
  Future<List<SyncRemoteUpdate>> pullDelta({
    required String merchantId,
    String? branchId,
    DateTime? since,
  }) async {
    if (!isConnected) {
      throw Exception('Network unreachable');
    }

    final updates = List<SyncRemoteUpdate>.from(pendingRemoteUpdates);
    if (since != null) {
      updates.removeWhere((u) => u.timestamp.isBefore(since));
    }
    return updates;
  }

  void reset() {
    isConnected = true;
    shouldFailAllPushes = false;
    failEventIds.clear();
    receivedEvents.clear();
    pendingRemoteUpdates.clear();
  }
}
