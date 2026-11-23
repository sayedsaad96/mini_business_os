import '../models/sync_event.dart';
import '../models/sync_result.dart';

abstract class SyncRepository {
  /// Enqueues a new sync event into the local outbox
  Future<void> enqueueEvent({
    required String merchantId,
    String? branchId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    int version = 1,
  });

  /// Returns count of pending unsynced events in outbox
  Future<int> getPendingEventsCount(String merchantId, {String? branchId});

  /// Streams pending events count in real-time
  Stream<int> watchPendingEventsCount(String merchantId, {String? branchId});

  /// Streams recent outbox events
  Stream<List<SyncEvent>> watchOutboxEvents(
    String merchantId, {
    String? branchId,
    int limit = 50,
  });

  /// Executes full sync cycle (push pending outbox + pull remote updates)
  Future<SyncSessionResult> syncAll({
    required String merchantId,
    String? branchId,
    bool force = false,
  });

  /// Retries all previously failed events
  Future<void> retryFailedEvents(String merchantId, {String? branchId});
}
