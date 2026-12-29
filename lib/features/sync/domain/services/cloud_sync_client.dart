import '../models/branch_watermark.dart';
import '../models/device_sync_status.dart';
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

abstract interface class BranchTotalsTransport {
  bool get supportsBranchTotals;
  Future<void> publishBranchTotals(Map<String, dynamic> snapshot);
}

abstract interface class PostingBundleTransport {
  bool get supportsPostingBundles;
}

/// Optional capability: fetch a fresh signed licence (and device token)
/// from the gateway before pushing the outbox during a sync session.
abstract interface class LicenceRefreshingClient {
  Future<LicenceRefreshResult?> refreshLicence();
}

/// Optional capability: server-authoritative device/epoch status and trusted
/// sync reference, fetched first on reconnect.
abstract interface class DeviceStatusClient {
  Future<DeviceSyncStatus?> fetchDeviceStatus();
}

/// Optional capability: restricted quarantine intake for a revoked device or
/// retired writer epoch. Active writers must keep using [CloudSyncClient].
abstract interface class RecoveryTransport {
  Future<SyncPushResult> pushRecoveryEvents(List<SyncEvent> events);
}

/// Optional capability: fetch the branch and device watermark used to
/// reconcile a cloud-linked branch after restoring a local backup.
abstract interface class WatermarkClient {
  Future<BranchWatermark?> fetchBranchWatermark();
}

/// Optional capability: one delta page at a time so the cursor advances only
/// after that page is applied locally in the same transaction.
abstract interface class PagedDeltaClient {
  Future<SyncDelta> pullDeltaPage({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  });
}
