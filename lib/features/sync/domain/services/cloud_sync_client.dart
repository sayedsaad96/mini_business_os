import '../models/licence_refresh_result.dart';
import '../models/sync_delta.dart';
import '../models/sync_event.dart';
import '../models/sync_result.dart';
import '../models/sync_scope.dart';

abstract class CloudSyncClient {
  /// Checks if the cloud backend is currently reachable
  Future<bool> checkConnection();

  /// Pushes events, returning exactly one outcome per submitted ID.
  /// A retry must reuse the same event ID and must be idempotent on the server.
  Future<SyncPushResult> pushEvents(List<SyncEvent> events);

  /// Reads the remote update batch for the requested scope, resuming after the
  /// previously saved server-issued [after] cursor when provided.
  /// The returned [SyncDelta.nextCursor] is durable only once the caller has
  /// applied the batch; re-delivery is safe because application is idempotent.
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  });
}

abstract interface class PostingBundleTransport {
  bool get supportsPostingBundles;
}

/// Optional capability: fetch a fresh signed licence (and device token)
/// from the gateway before pushing the outbox during a sync session.
abstract interface class LicenceRefreshingClient {
  Future<LicenceRefreshResult?> refreshLicence();
}
