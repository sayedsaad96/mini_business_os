import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../activation/domain/models/device_licence.dart';
import '../../../activation/domain/services/device_licence_store.dart';
import '../../domain/models/sync_event.dart';
import '../../domain/models/sync_remote_update.dart';
import '../../domain/models/sync_result.dart';
import '../../domain/models/sync_scope.dart';
import '../../domain/repositories/sync_repository.dart';
import '../../domain/services/cloud_sync_client.dart';
import '../services/connectivity_service.dart';

class SyncRepositoryImpl implements SyncRepository {
  final AppDatabase _db;
  final CloudSyncClient? _client;
  final ConnectivityService _connectivity;
  final Uuid _uuid;

  Future<void> _outboxWork = Future<void>.value();
  static const _unfinishedStatuses = ['pending', 'syncing', 'failed'];
  static const _unconfirmedPush = 'تعذّر تأكيد استلام العمليات المرسلة.';
  static const _eventRejected = 'لم يؤكد الخادم استلام هذه العملية.';

  /// Rejections that cannot become valid by retrying the same event.
  static const _permanentRejections = {
    'identity_incomplete',
    'unsupported_schema_version',
    'writer_scope_invalid',
    'payload_hash_mismatch',
    'effects_invalid',
    'scope_mismatch',
    'transaction_mismatch',
    'event_identity_conflict',
    'sequence_conflict',
    'invalid_bundle',
    'event_id_mismatch',
  };

  SyncRepositoryImpl(
    this._db,
    this._client,
    this._connectivity, {
    Uuid? uuid,
    this._licenceStore,
    this._licenceVerifier,
  }) : _uuid = uuid ?? const Uuid();

  /// When wired, each sync session first refreshes the signed device
  /// licence (subscription status/grace) from the gateway. A failed refresh
  /// keeps the cached licence and never blocks delivery of the committed
  /// outbox.
  final DeviceLicenceStore? _licenceStore;
  final DeviceLicenceVerifier? _licenceVerifier;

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
    await _db
        .into(_db.syncOutbox)
        .insert(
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
  Future<int> getPendingEventsCount(
    String merchantId, {
    String? branchId,
  }) async {
    final count = _db.syncOutbox.id.count();
    final row = await _unfinishedEvents(
      merchantId,
      branchId,
      count,
    ).getSingle();
    return row.read(count) ?? 0;
  }

  @override
  Stream<int> watchPendingEventsCount(String merchantId, {String? branchId}) {
    final count = _db.syncOutbox.id.count();
    return _unfinishedEvents(
      merchantId,
      branchId,
      count,
    ).watchSingle().map((row) => row.read(count) ?? 0);
  }

  JoinedSelectStatement<$SyncOutboxTable, SyncOutboxEntry> _unfinishedEvents(
    String merchantId,
    String? branchId,
    Expression<int> count,
  ) => _db.selectOnly(_db.syncOutbox)
    ..addColumns([count])
    ..where(_outboxScope(merchantId, branchId))
    ..where(_db.syncOutbox.status.isIn(_unfinishedStatuses));

  @override
  Stream<List<SyncEvent>> watchOutboxEvents(
    String merchantId, {
    String? branchId,
    int limit = 50,
  }) {
    final query = _db.select(_db.syncOutbox)
      ..where((_) => _outboxScope(merchantId, branchId))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)])
      ..limit(limit);

    return query.watch().map((rows) => rows.map(SyncEvent.fromEntry).toList());
  }

  Expression<bool> _outboxScope(String merchantId, String? branchId) => _scope(
    _db.syncOutbox.merchantId,
    _db.syncOutbox.branchId,
    merchantId,
    branchId,
  );

  Expression<bool> _legacyEventsInScope(String merchantId, String? branchId) =>
      _outboxScope(merchantId, branchId) &
      _db.syncOutbox.entityType.equals(postingBundleEntityType).not();

  Expression<bool> _scope(
    TextColumn merchant,
    TextColumn branch,
    String merchantId,
    String? branchId,
  ) {
    final matchesMerchant = merchant.equals(merchantId);
    return branchId == null
        ? matchesMerchant
        : matchesMerchant & branch.equals(branchId);
  }

  // Views share this repository, including branch and merchant-wide sessions.
  Future<T> _serialize<T>(Future<T> Function() work) {
    final result = _outboxWork.then((_) => work());
    _outboxWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  @override
  Future<SyncSessionResult> syncAll({
    required String merchantId,
    String? branchId,
    bool force = false,
  }) => _serialize(() => _sync(merchantId, branchId, force: force));

  Future<SyncSessionResult> _sync(
    String merchantId,
    String? branchId, {
    required bool force,
  }) async {
    final client = _client;
    if (client == null) {
      return _session(
        isConnected: false,
        error: 'خدمة المزامنة السحابية غير مهيأة.',
      );
    }
    if (!await _connectivity.checkOnline()) {
      return _session(isConnected: false, error: 'لا يوجد اتصال بالإنترنت.');
    }
    if (!await _isCloudReachable(client)) {
      return _session(
        isConnected: false,
        error: 'تعذّر الوصول إلى خدمة المزامنة.',
      );
    }

    // Reconnect order: refresh entitlement first, then deliver/push. The
    // refreshed licence gates new local postings; committed outbox events
    // are still delivered below either way (recovery intake).
    await _refreshLicence(client, merchantId, branchId);

    final supportsBundles =
        client is PostingBundleTransport &&
        (client as PostingBundleTransport).supportsPostingBundles;
    final eligibleScope = supportsBundles
        ? _outboxScope(merchantId, branchId)
        : _legacyEventsInScope(merchantId, branchId);
    final entries = await _findOutboxBatch(eligibleScope, force: force);

    var pushResult = const SyncPushResult();
    if (entries.isNotEmpty) {
      final acknowledgement = await _sendBatch(client, entries);
      if (acknowledgement == null) {
        await (_db.update(_db.syncOutbox)..where(
              (tbl) =>
                  eligibleScope & tbl.id.isIn(entries.map((row) => row.id)),
            ))
            .write(
              const SyncOutboxCompanion(lastError: Value(_unconfirmedPush)),
            );
        return _session(failed: entries.length, error: _unconfirmedPush);
      }
      pushResult = acknowledgement;
      await _recordPushOutcomes(entries, pushResult);
    }

    return _pullWithPushOutcome(client, merchantId, branchId, pushResult);
  }

  Future<List<SyncOutboxEntry>> _findOutboxBatch(
    Expression<bool> eligibleScope, {
    required bool force,
  }) async {
    // Recover markers left by older versions. New sends leave events pending
    // until the acknowledgement is committed.
    await (_db.update(_db.syncOutbox)
          ..where((tbl) => eligibleScope & tbl.status.equals('syncing')))
        .write(const SyncOutboxCompanion(status: Value('pending')));

    final statuses = force ? const ['pending', 'failed'] : const ['pending'];
    final query = _db.select(_db.syncOutbox)
      ..where((_) => eligibleScope)
      ..where((tbl) => tbl.status.isIn(statuses))
      ..orderBy([
        (tbl) => OrderingTerm.asc(tbl.createdAt),
        (tbl) => OrderingTerm.asc(tbl.rowId),
      ])
      ..limit(50);
    return query.get();
  }

  Future<SyncSessionResult> _pullWithPushOutcome(
    CloudSyncClient client,
    String merchantId,
    String? branchId,
    SyncPushResult pushOutcome,
  ) async {
    final pushed = pushOutcome.successfulEventIds.length;
    final failed = pushOutcome.failedEventErrors.length;

    // Reconnect order: owner decisions and access changes are applied before
    // anything else. Posting history has its own cursor and never replays the
    // branch's own committed bundles into the local ledger.
    final control = await _pullScope(
      client,
      merchantId,
      branchId,
      SyncScope.control,
    );
    if (control.error != null) {
      return _session(pushed: pushed, failed: failed, error: control.error);
    }
    final posting = await _pullScope(
      client,
      merchantId,
      branchId,
      SyncScope.posting,
    );
    return _session(
      pushed: pushed,
      failed: failed,
      pulled: control.applied,
      error: posting.error,
    );
  }

  Future<({int applied, String? error})> _pullScope(
    CloudSyncClient client,
    String merchantId,
    String? branchId,
    SyncScope scope,
  ) async {
    try {
      final delta = await client.pullDelta(
        merchantId: merchantId,
        branchId: branchId,
        after: await _readPullCursor(merchantId, branchId, scope),
        scope: scope,
      );
      // The page is applied and its cursor stored in one local transaction:
      // a crash either replays the same idempotent page or keeps the old
      // cursor, never a half-applied batch with an advanced pointer.
      final applied = await _db.transaction(() async {
        var count = 0;
        if (scope == SyncScope.control) {
          for (final update in delta.updates) {
            count += await _applyRemoteUpdate(update, merchantId, branchId);
          }
        }
        await _savePullCursor(merchantId, branchId, scope, delta.nextCursor);
        return count;
      });
      return (applied: applied, error: null);
    } catch (_) {
      return (
        applied: 0,
        error: scope == SyncScope.control
            ? 'تعذّر تطبيق تحديثات المزامنة الواردة.'
            : 'تعذّر تحديث مؤشر حزم الترحيل.',
      );
    }
  }

  String _pullScopeKey(SyncScope scope, String? branchId) =>
      '${scope.wireValue}:${branchId ?? ''}';

  Future<String?> _readPullCursor(
    String merchantId,
    String? branchId,
    SyncScope scope,
  ) async {
    final row =
        await (_db.select(_db.syncPullCursors)
              ..where(
                (tbl) =>
                    tbl.merchantId.equals(merchantId) &
                    tbl.scopeKey.equals(_pullScopeKey(scope, branchId)),
              )
              ..limit(1))
            .getSingleOrNull();
    return row?.cursorToken;
  }

  Future<void> _savePullCursor(
    String merchantId,
    String? branchId,
    SyncScope scope,
    String? cursorToken,
  ) async {
    final scopeKey = _pullScopeKey(scope, branchId);
    if (cursorToken == null) {
      // The server retired its cursor for this scope; restart from the
      // beginning on the next pull.
      await (_db.delete(_db.syncPullCursors)..where(
            (tbl) =>
                tbl.merchantId.equals(merchantId) &
                tbl.scopeKey.equals(scopeKey),
          ))
          .go();
      return;
    }
    final existing =
        await (_db.select(_db.syncPullCursors)
              ..where(
                (tbl) =>
                    tbl.merchantId.equals(merchantId) &
                    tbl.scopeKey.equals(scopeKey),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.syncPullCursors)
          .insert(
            SyncPullCursorsCompanion.insert(
              merchantId: merchantId,
              scopeKey: scopeKey,
              cursorToken: cursorToken,
              updatedAt: DateTime.now(),
            ),
          );
    } else {
      await (_db.update(_db.syncPullCursors)..where(
            (tbl) =>
                tbl.merchantId.equals(merchantId) &
                tbl.scopeKey.equals(scopeKey),
          ))
          .write(
            SyncPullCursorsCompanion(
              cursorToken: Value(cursorToken),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
  }

  Future<void> _refreshLicence(
    CloudSyncClient client,
    String merchantId,
    String? branchId,
  ) async {
    final store = _licenceStore;
    final verifier = _licenceVerifier;
    if (store == null || verifier == null) return;
    if (client is! LicenceRefreshingClient) return;
    final refreshingClient = client as LicenceRefreshingClient;
    try {
      final result = await refreshingClient.refreshLicence();
      if (result == null) return;
      final licence = verifier.verify(result.licenceToken);
      final devices =
          await (_db.select(_db.devices)
                ..where((row) => row.isActive.equals(true))
                ..limit(2))
              .get();
      if (devices.length != 1) return;
      final device = devices.single;
      if (licence.merchantId != merchantId ||
          licence.merchantId != device.merchantId ||
          licence.deviceId != device.id ||
          device.branchId == null ||
          licence.branchId != device.branchId ||
          (branchId != null && licence.branchId != branchId)) {
        return;
      }
      final writerId = licence.writerId;
      if (licence.isWriter) {
        if (writerId == null ||
            writerId.trim().isEmpty ||
            licence.writerEpoch <= 0) {
          return;
        }
      } else if (writerId != null || licence.writerEpoch != 0) {
        return;
      }
      // Never silently accept a retired or lower writer epoch from an old
      // cached licence, nor swap writer identity at the same epoch.
      final cachedToken = store.cached?.licenceToken;
      if (cachedToken != null && cachedToken.isNotEmpty) {
        try {
          final previous = verifier.verify(cachedToken);
          final sameDevice =
              previous.merchantId == licence.merchantId &&
              previous.branchId == licence.branchId &&
              previous.deviceId == licence.deviceId;
          if (sameDevice) {
            if (previous.role != licence.role) return;
            if (licence.isWriter) {
              if (previous.writerEpoch > licence.writerEpoch) return;
              if (previous.writerEpoch == licence.writerEpoch &&
                  previous.writerId != licence.writerId) {
                return;
              }
            }
          }
        } on FormatException {
          // The cached licence cannot be verified by this build (for example
          // a legacy unsigned token); the fresh verified licence replaces it.
        }
      }
      await store.save(
        StoredDeviceCredentials(
          licenceToken: result.licenceToken,
          deviceToken: result.deviceToken ?? store.cached?.deviceToken,
          production: true,
        ),
      );
    } catch (_) {
      // Keep the cached licence; the existing outbox delivery proceeds.
    }
  }

  Future<bool> _isCloudReachable(CloudSyncClient client) async {
    try {
      return await client.checkConnection();
    } catch (_) {
      return false;
    }
  }

  // A missing or invalid response leaves all submitted IDs eligible to retry.
  Future<SyncPushResult?> _sendBatch(
    CloudSyncClient client,
    List<SyncOutboxEntry> entries,
  ) async {
    final events = entries.map(SyncEvent.fromEntry).toList();
    final sentIds = events.map((event) => event.id);
    try {
      final response = await client.pushEvents(events);
      final acknowledgedIds = [
        ...response.successfulEventIds,
        ...response.failedEventErrors.keys,
      ];
      if (acknowledgedIds.length == events.length &&
          acknowledgedIds.toSet().containsAll(sentIds)) {
        return response;
      }
    } catch (_) {
      // A network error is ambiguous. Keep the same event identity for retry.
    }
    return null;
  }

  Future<void> _recordPushOutcomes(
    List<SyncOutboxEntry> entries,
    SyncPushResult result,
  ) => _db.transaction(() async {
    final syncedAt = DateTime.now();
    if (result.successfulEventIds.isNotEmpty) {
      await (_db.update(
        _db.syncOutbox,
      )..where((tbl) => tbl.id.isIn(result.successfulEventIds))).write(
        SyncOutboxCompanion(
          status: const Value('synced'),
          syncedAt: Value(syncedAt),
          lastError: const Value(null),
        ),
      );
    }

    for (final entry in entries) {
      if (!result.failedEventErrors.containsKey(entry.id)) continue;
      final error = result.failedEventErrors[entry.id] ?? _eventRejected;
      final retries = entry.retryCount + 1;
      final permanent = _permanentRejections.any(
        (code) => error == code || error.startsWith('$code:'),
      );
      await (_db.update(
        _db.syncOutbox,
      )..where((tbl) => tbl.id.equals(entry.id))).write(
        SyncOutboxCompanion(
          status: Value(permanent || retries >= 5 ? 'failed' : 'pending'),
          retryCount: Value(retries),
          lastError: Value(error),
        ),
      );
    }
  });

  SyncSessionResult _session({
    int pushed = 0,
    int failed = 0,
    int pulled = 0,
    bool isConnected = true,
    String? error,
  }) => SyncSessionResult(
    pushedCount: pushed,
    failedPushCount: failed,
    pulledCount: pulled,
    isConnected: isConnected,
    errorMessage: error,
    timestamp: DateTime.now(),
  );

  Future<int> _applyRemoteUpdate(
    SyncRemoteUpdate update,
    String merchantId,
    String? branchId,
  ) {
    switch ((update.entityType, update.action)) {
      case ('approval_request', 'approval'):
        final status = update.data['status'];
        const resolved = {
          'approved',
          'approvedLocally',
          'emergencyOverride',
          'rejected',
        };
        if (status is! String || !resolved.contains(status)) {
          throw const FormatException('Unsupported approval decision');
        }
        final note = update.data['decision_notes'] ?? update.data['reason'];
        return (_db.update(_db.approvalRequests)..where(
              (row) =>
                  _scope(row.merchantId, row.branchId, merchantId, branchId) &
                  row.id.equals(update.entityId) &
                  row.status.equals('pending'),
            ))
            .write(
              ApprovalRequestsCompanion(
                status: Value(status),
                reason: Value(note is String ? note : null),
                resolvedAt: Value(update.timestamp),
              ),
            );

      case ('user', 'revocation'):
        return (_db.update(_db.users)..where(
              (row) =>
                  _scope(row.merchantId, row.branchId, merchantId, branchId) &
                  row.id.equals(update.entityId) &
                  row.isActive.equals(true),
            ))
            .write(const UsersCompanion(isActive: Value(false)));

      case ('product', 'upsert'):
        final name = update.data['name'] as String?;
        final price = update.data['default_selling_price'] as int?;
        return (_db.update(_db.products)..where(
              (row) =>
                  _scope(row.merchantId, row.branchId, merchantId, branchId) &
                  row.id.equals(update.entityId) &
                  row.updatedAt.isSmallerOrEqualValue(update.timestamp) &
                  ((name == null
                          ? const Constant(false)
                          : row.name.equals(name).not()) |
                      (price == null
                          ? const Constant(false)
                          : row.defaultSellingPrice.equals(price).not())),
            ))
            .write(
              ProductsCompanion(
                name: name == null ? const Value.absent() : Value(name),
                defaultSellingPrice: price == null
                    ? const Value.absent()
                    : Value(price),
                updatedAt: Value(update.timestamp),
              ),
            );

      // A posting/legacy bundle is committed history, never a local mutation.
      // It advances the posting cursor without touching inventory, parties,
      // cash, tax, document numbers or the outbox.
      case ('posting_bundle', _):
      case ('sale', 'insert'):
      case ('sale', 'upsert'):
      case ('sale', 'update'):
        return Future.value(0);

      default:
        if (update.action == 'upsert' && update.data['effects'] is Map) {
          return Future.value(0);
        }
        throw const FormatException('Unsupported sync update');
    }
  }

  @override
  Future<void> retryFailedEvents(String merchantId, {String? branchId}) =>
      _serialize(() async {
        await (_db.update(_db.syncOutbox)
              ..where((_) => _outboxScope(merchantId, branchId))
              ..where((tbl) => tbl.status.equals('failed')))
            .write(
              const SyncOutboxCompanion(
                status: Value('pending'),
                retryCount: Value(0),
              ),
            );
      });
}
