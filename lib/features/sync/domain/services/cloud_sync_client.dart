import '../models/sync_event.dart';
import '../models/sync_remote_update.dart';
import '../models/sync_result.dart';

abstract class CloudSyncClient {
  /// Checks if the cloud backend is currently reachable
  Future<bool> checkConnection();

  /// Pushes a batch of outbox sync events to the cloud.
  /// Implementations must guarantee idempotent upsert.
  Future<SyncPushResult> pushEvents(List<SyncEvent> events);

  /// Pulls remote delta updates (approvals, master data changes) since last sync
  Future<List<SyncRemoteUpdate>> pullDelta({
    required String merchantId,
    String? branchId,
    DateTime? since,
  });
}
