import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/sync_event.dart';
import '../../domain/models/sync_remote_update.dart';
import '../../domain/models/sync_result.dart';
import '../../domain/repositories/sync_repository.dart';
import '../../domain/services/cloud_sync_client.dart';
import '../services/connectivity_service.dart';

class SyncRepositoryImpl implements SyncRepository {
  final AppDatabase _db;
  final CloudSyncClient _client;
  final ConnectivityService _connectivity;
  final Uuid _uuid;

  DateTime? _lastPulledAt;

  SyncRepositoryImpl(
    this._db,
    this._client,
    this._connectivity, [
    Uuid? uuid,
  ]) : _uuid = uuid ?? const Uuid();

  @override
  Future<void> enqueueEvent({
    required String merchantId,
    String? branchId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    int version = 1,
  }) async {
    final eventId = _uuid.v4();
    await _db.into(_db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: eventId,
            merchantId: merchantId,
            branchId: Value(branchId),
            entityType: entityType,
            entityId: entityId,
            operation: operation,
            payload: jsonEncode(payload),
            version: Value(version),
            status: const Value('pending'),
            createdAt: DateTime.now(),
          ),
        );
  }

  @override
  Future<int> getPendingEventsCount(String merchantId) async {
    final query = _db.selectOnly(_db.syncOutbox)
      ..addColumns([_db.syncOutbox.id.count()])
      ..where(_db.syncOutbox.merchantId.equals(merchantId))
      ..where(_db.syncOutbox.status.isIn(const ['pending', 'syncing', 'failed']));

    final result = await query.getSingle();
    return result.read(_db.syncOutbox.id.count()) ?? 0;
  }

  @override
  Stream<int> watchPendingEventsCount(String merchantId) {
    final query = _db.selectOnly(_db.syncOutbox)
      ..addColumns([_db.syncOutbox.id.count()])
      ..where(_db.syncOutbox.merchantId.equals(merchantId))
      ..where(_db.syncOutbox.status.isIn(const ['pending', 'syncing', 'failed']));

    return query.watchSingle().map((row) => row.read(_db.syncOutbox.id.count()) ?? 0);
  }

  @override
  Stream<List<SyncEvent>> watchOutboxEvents(String merchantId, {int limit = 50}) {
    final query = _db.select(_db.syncOutbox)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)])
      ..limit(limit);

    return query.watch().map((rows) => rows.map(SyncEvent.fromEntry).toList());
  }

  @override
  Future<SyncSessionResult> syncAll({
    required String merchantId,
    String? branchId,
    bool force = false,
  }) async {
    // 1. Connectivity Check
    final isOnline = (await _connectivity.checkOnline()) && (await _client.checkConnection());
    if (!isOnline) {
      return SyncSessionResult(
        pushedCount: 0,
        failedPushCount: 0,
        pulledCount: 0,
        isConnected: false,
        errorMessage: 'لا يوجد اتصال بالإنترنت أو تعذر الوصول للسيرفر السحابي',
        timestamp: DateTime.now(),
      );
    }

    // 2. Fetch pending events
    final statuses = force ? const ['pending', 'failed'] : const ['pending'];
    final pendingQuery = _db.select(_db.syncOutbox)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.isIn(statuses))
      // Posting bundles remain queued until the production transport supports them.
      ..where((tbl) => tbl.entityType.equals(postingBundleEntityType).not())
      ..orderBy([(tbl) => OrderingTerm.asc(tbl.createdAt)])
      ..limit(50);

    final entries = await pendingQuery.get();
    if (entries.isEmpty) {
      // Still pull updates even if outbox is empty
      final pulledCount = await _pullAndApplyDelta(merchantId: merchantId, branchId: branchId);
      return SyncSessionResult(
        pushedCount: 0,
        failedPushCount: 0,
        pulledCount: pulledCount,
        isConnected: true,
        timestamp: DateTime.now(),
      );
    }

    final events = entries.map(SyncEvent.fromEntry).toList();
    final eventIds = events.map((e) => e.id).toList();

    // 3. Mark as syncing
    await (_db.update(_db.syncOutbox)..where((tbl) => tbl.id.isIn(eventIds))).write(
      const SyncOutboxCompanion(status: Value('syncing')),
    );

    // 4. Push to Cloud
    SyncPushResult pushResult;
    try {
      pushResult = await _client.pushEvents(events);
    } catch (e) {
      // Revert batch to pending/failed on network exception
      await (_db.update(_db.syncOutbox)..where((tbl) => tbl.id.isIn(eventIds))).write(
        SyncOutboxCompanion(
          status: const Value('pending'),
          lastError: Value(e.toString()),
        ),
      );
      return SyncSessionResult(
        pushedCount: 0,
        failedPushCount: events.length,
        pulledCount: 0,
        isConnected: true,
        errorMessage: 'فشل إرسال الأحداث للسحابة: $e',
        timestamp: DateTime.now(),
      );
    }

    // 5. Update successfully synced events
    if (pushResult.successfulEventIds.isNotEmpty) {
      final now = DateTime.now();
      await (_db.update(_db.syncOutbox)..where((tbl) => tbl.id.isIn(pushResult.successfulEventIds))).write(
        SyncOutboxCompanion(
          status: const Value('synced'),
          syncedAt: Value(now),
          lastError: const Value(null),
        ),
      );
    }

    // 6. Update failed events
    for (final entry in pushResult.failedEventErrors.entries) {
      final eventId = entry.key;
      final errorMsg = entry.value;

      final existing = entries.firstWhere((e) => e.id == eventId);
      final newRetryCount = existing.retryCount + 1;
      final newStatus = newRetryCount >= 5 ? 'failed' : 'pending';

      await (_db.update(_db.syncOutbox)..where((tbl) => tbl.id.equals(eventId))).write(
        SyncOutboxCompanion(
          status: Value(newStatus),
          retryCount: Value(newRetryCount),
          lastError: Value(errorMsg),
        ),
      );
    }

    // 7. Pull and apply remote updates
    final pulledCount = await _pullAndApplyDelta(merchantId: merchantId, branchId: branchId);

    return SyncSessionResult(
      pushedCount: pushResult.successfulEventIds.length,
      failedPushCount: pushResult.failedEventErrors.length,
      pulledCount: pulledCount,
      isConnected: true,
      timestamp: DateTime.now(),
    );
  }

  Future<int> _pullAndApplyDelta({
    required String merchantId,
    String? branchId,
  }) async {
    try {
      final remoteUpdates = await _client.pullDelta(
        merchantId: merchantId,
        branchId: branchId,
        since: _lastPulledAt,
      );

      for (final update in remoteUpdates) {
        await _applyRemoteUpdate(update, merchantId: merchantId, branchId: branchId);
      }

      _lastPulledAt = DateTime.now();
      return remoteUpdates.length;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _applyRemoteUpdate(SyncRemoteUpdate update, {
    required String merchantId, required String? branchId,
  }) async {
    switch (update.action) {
      case 'approval':
        // Update ApprovalRequest table locally
        if (update.entityType == 'approval_request') {
          final status = update.data['status'] as String?;
          final notes = update.data['decision_notes'] as String?;
          if (status != null) {
            await (_db.update(_db.approvalRequests)
                  ..where((tbl) => tbl.id.equals(update.entityId)))
                .write(
              ApprovalRequestsCompanion(
                status: Value(status),
                reason: Value(notes),
                resolvedAt: Value(DateTime.now()),
              ),
            );
          }
        }
        break;

      case 'revocation':
        // If staff member disabled remotely, deactivate user locally
        if (update.entityType == 'user') {
          await (_db.update(_db.users)..where((tbl) => tbl.id.equals(update.entityId))).write(
            const UsersCompanion(isActive: Value(false)),
          );
        }
        break;

      case 'upsert':
        if (update.entityType == 'product' && branchId != null) {
          final name = update.data['name'] as String?;
          final defaultPrice = update.data['default_selling_price'] as int?;
          if (name != null || defaultPrice != null) {
            await (_db.update(_db.products)..where((tbl) =>
              tbl.id.equals(update.entityId) & tbl.merchantId.equals(merchantId) &
              tbl.branchId.equals(branchId))).write(
              ProductsCompanion(
                name: name != null ? Value(name) : const Value.absent(),
                defaultSellingPrice: defaultPrice != null ? Value(defaultPrice) : const Value.absent(),
                updatedAt: Value(DateTime.now()),
              ),
            );
          }
        }
        break;
    }
  }

  @override
  Future<void> retryFailedEvents(String merchantId) async {
    await (_db.update(_db.syncOutbox)
          ..where((tbl) => tbl.merchantId.equals(merchantId))
          ..where((tbl) => tbl.status.equals('failed')))
        .write(
      const SyncOutboxCompanion(
        status: Value('pending'),
        retryCount: Value(0),
      ),
    );
  }
}
