import '../models/sync_event.dart';
import '../models/sync_remote_update.dart';
import '../models/sync_result.dart';

abstract class CloudSyncClient {
  /// Checks if the cloud backend is currently reachable
  Future<bool> checkConnection();

  /// Pushes legacy events, returning exactly one outcome per submitted ID.
  /// A retry must reuse the same event ID and must be idempotent on the server.
  Future<SyncPushResult> pushEvents(List<SyncEvent> events);

  /// Reads the legacy update batch for the requested scope.
  /// Durable pagination requires a separate, server-issued cursor contract.
  Future<List<SyncRemoteUpdate>> pullDelta({
    required String merchantId,
    String? branchId,
  });
}
