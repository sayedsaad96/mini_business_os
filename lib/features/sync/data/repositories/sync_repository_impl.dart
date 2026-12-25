import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../activation/domain/models/device_licence.dart';
import '../../../activation/domain/services/device_licence_store.dart';
import '../../../auth/domain/models/policy_limit.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../domain/models/branch_watermark.dart';
import '../../domain/models/device_sync_status.dart';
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
  static const _clockTolerance = Duration(minutes: 5);
  static const _maxDeltaPages = 50;
  static const _metaDeviceStatus = 'device_status';
  static const _metaServerTime = 'server_time';
  static const _metaLastSyncAt = 'last_sync_at';
  static const _metaLastSequence = 'last_sequence';
  static const _metaPolicyVersion = 'policy_version';
  static const _metaClockRollback = 'clock_rollback';
  static const _metaRestoreReconciliationRequired =
      'restore_reconciliation_required';
  static const _metaLastReconciledAt = 'last_reconciled_at';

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
    this._onEmployeeDisabled,
  }) : _uuid = uuid ?? const Uuid();

  /// When wired, each sync session first refreshes the signed device
  /// licence (subscription status/grace) from the gateway. A failed refresh
  /// keeps the cached licence and never blocks delivery of the committed
  /// outbox.
  final DeviceLicenceStore? _licenceStore;
  final DeviceLicenceVerifier? _licenceVerifier;

  /// Called when a control update disables a staff member so the app layer
  /// can lock that employee's active terminal session before any new write.
  final void Function(String userId)? _onEmployeeDisabled;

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
    final actorId = _actorIdFromPayloadMap(payload);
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
            createdAt: DateTime.now().toUtc(),
            actorId: actorId == null ? const Value.absent() : Value(actorId),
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

  /// Runs [work] while all sync cycles are suspended on this repository.
  /// Used by backup restore so sync and database replacement cannot overlap.
  Future<T> runExclusive<T>(Future<T> Function() work) => _serialize(work);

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

    // Reconnect order: device/epoch status first, then staff/membership/role/
    // policy revocations, then entitlement, then outbox delivery and history.
    final status = await _refreshDeviceStatus(client);
    final recovery = await _recoveryRequired(status);
    final control = await _pullScope(
      client,
      merchantId,
      branchId,
      SyncScope.control,
    );

    await _refreshLicence(client, merchantId, branchId);

    if (await _readMeta(_metaRestoreReconciliationRequired) == 'true') {
      final reconcileError = await _reconcileRestoredBranch(
        client,
        merchantId,
        branchId,
        status: status,
        recovery: recovery,
      );
      if (reconcileError != null) {
        return _session(
          pulled: control.applied,
          error: reconcileError,
        );
      }
    }

    final supportsBundles =
        client is PostingBundleTransport &&
        (client as PostingBundleTransport).supportsPostingBundles;
    final eligibleScope = supportsBundles
        ? _outboxScope(merchantId, branchId)
        : _legacyEventsInScope(merchantId, branchId);
    final entries = await _findOutboxBatch(eligibleScope, force: force);

    var pushResult = const SyncPushResult();
    if (entries.isNotEmpty) {
      final acknowledgement = await _sendBatch(
        client,
        entries,
        recovery: recovery,
      );
      if (acknowledgement == null) {
        await (_db.update(_db.syncOutbox)..where(
              (tbl) =>
                  eligibleScope & tbl.id.isIn(entries.map((row) => row.id)),
            ))
            .write(
              const SyncOutboxCompanion(lastError: Value(_unconfirmedPush)),
            );
        return _session(
          failed: entries.length,
          pulled: control.applied,
          error: _unconfirmedPush,
        );
      }
      pushResult = acknowledgement;
      await _recordPushOutcomes(entries, pushResult);
    }

    final pushed = pushResult.successfulEventIds.length;
    final failed = pushResult.failedEventErrors.length;
    if (control.error != null) {
      return _session(
        pushed: pushed,
        failed: failed,
        pulled: control.applied,
        error: control.error,
      );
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

  Future<String?> _reconcileRestoredBranch(
    CloudSyncClient client,
    String merchantId,
    String? branchId, {
    required DeviceSyncStatus? status,
    required bool recovery,
  }) async {
    // Retired or revoked devices stay locked in read-only mode; their pending
    // committed outbox entries continue to the quarantine recovery intake.
    if (recovery || (status != null && !status.isActiveWriter)) {
      return null;
    }

    final devices = await (_db.select(_db.devices)
          ..where((row) => row.isActive.equals(true))
          ..limit(2))
        .get();
    final activeDevice = devices.length == 1 ? devices.single : null;
    if (activeDevice == null ||
        activeDevice.merchantId != merchantId ||
        activeDevice.branchId == null ||
        (branchId != null && activeDevice.branchId != branchId)) {
      return 'تعذّر إتمام المصالحة السحابية: هوية الجهاز النشط غير مطابقة.';
    }
    final activeBranchId = activeDevice.branchId!;

    int? licenceEpoch;
    final store = _licenceStore;
    final verifier = _licenceVerifier;
    if (store != null && verifier != null) {
      final token = (store.cached ?? await store.load())?.licenceToken;
      if (token == null || token.isEmpty) {
        return 'ترخيص الجهاز مطلوب لإتمام المصالحة السحابية بعد الاستعادة.';
      }
      try {
        final licence = verifier.verify(token);
        if (!licence.isWriter ||
            licence.merchantId != merchantId ||
            licence.branchId != activeBranchId ||
            licence.deviceId != activeDevice.id ||
            !licence.isUsableAt(DateTime.now())) {
          return 'ترخيص الجهاز غير صالح أو منتهي لإتمام المصالحة السحابية.';
        }
        licenceEpoch = licence.writerEpoch;
      } on FormatException {
        return 'تعذّر التحقق من ترخيص الجهاز أثناء المصالحة السحابية.';
      }
    }

    BranchWatermark? watermark;
    if (client is WatermarkClient) {
      try {
        watermark = await (client as WatermarkClient).fetchBranchWatermark();
      } catch (_) {
        return 'تعذّر جلب مؤشر الخادم لإتمام المصالحة السحابية.';
      }
      if (watermark != null) {
        if (watermark.merchantId != merchantId ||
            watermark.branchId != activeBranchId ||
            watermark.deviceId != activeDevice.id) {
          return 'مؤشر الخادم لا يطابق الفرع أو الجهاز الحالي.';
        }
        if (!watermark.isActiveWriter) {
          return null;
        }
      }
    }

    final ({List<SyncRemoteUpdate> updates, String? nextCursor}) pulled;
    try {
      pulled = await _pullAllPostingUpdates(client, merchantId, activeBranchId);
    } catch (_) {
      return 'تعذّر جلب سجل حزم الترحيل للمصالحة السحابية.';
    }

    final activeEpoch =
        watermark?.writerEpoch ??
        (status != null && status.writerEpoch > 0 ? status.writerEpoch : null) ??
        licenceEpoch ??
        1;
    final conflictError = await _db.transaction(() async {
      final outboxRows = await (_db.select(_db.syncOutbox)
            ..where(
              (tbl) =>
                  tbl.merchantId.equals(merchantId) &
                  tbl.branchId.equals(activeBranchId),
            ))
          .get();
      final outboxById = {for (final row in outboxRows) row.id: row};
      final receiptRows = await (_db.select(_db.postingReceipts)
            ..where(
              (tbl) =>
                  tbl.merchantId.equals(merchantId) &
                  tbl.branchId.equals(activeBranchId),
            ))
          .get();
      final receiptByEventId = {for (final row in receiptRows) row.eventId: row};

      final now = DateTime.now().toUtc();
      var hasConflict = false;
      var maxPulledSequence = 0;
      final docNumberMax = <(String, int), int>{};
      final branchHex = _hexEncode(activeBranchId);

      void recordDocNumber(String docType, String number) {
        final typeHex = _hexEncode(docType);
        final prefix = 'P-$branchHex-$typeHex-';
        if (!number.startsWith(prefix)) return;
        final suffix = number.substring(prefix.length);
        final parts = suffix.split('-');
        if (parts.length != 2) return;
        final epoch = int.tryParse(parts[0]);
        final seq = int.tryParse(parts[1]);
        if (epoch == null || seq == null || epoch <= 0 || seq <= 0) return;
        final key = (docType, epoch);
        final prev = docNumberMax[key] ?? 0;
        if (seq > prev) docNumberMax[key] = seq;
      }

      for (final update in pulled.updates) {
        final data = update.data;
        final serverHash = data['payload_hash'] as String?;
        final serverRequestHash = data['request_hash'] as String?;

        final localOutbox = outboxById[update.id];
        if (localOutbox != null) {
          final localHash = _payloadHash(localOutbox.payload);
          if (serverHash != null &&
              localHash != null &&
              serverHash != localHash) {
            hasConflict = true;
            await (_db.update(_db.syncOutbox)
                  ..where((tbl) => tbl.id.equals(localOutbox.id)))
                .write(
                  const SyncOutboxCompanion(
                    status: Value('failed'),
                    lastError: Value(
                      'event_identity_conflict: تعارض بصمة الحدث أثناء المصالحة السحابية',
                    ),
                  ),
                );
          } else if (serverHash != null && localHash == serverHash) {
            await (_db.update(_db.syncOutbox)
                  ..where((tbl) => tbl.id.equals(localOutbox.id)))
                .write(
                  SyncOutboxCompanion(
                    status: const Value('synced'),
                    syncedAt: Value(now),
                    lastError: const Value(null),
                  ),
                );
          }
        }

        final localReceipt = receiptByEventId[update.id];
        if (localReceipt != null &&
            serverRequestHash != null &&
            serverRequestHash != localReceipt.payloadHash) {
          hasConflict = true;
        }

        final rawDeviceId = data['device_id'];
        final rawEpoch = _asInt(data['writer_epoch']);
        final rawSeq = _asInt(data['device_sequence']);
        if (rawDeviceId == activeDevice.id &&
            rawEpoch == activeEpoch &&
            rawSeq != null &&
            rawSeq > maxPulledSequence) {
          maxPulledSequence = rawSeq;
        }

        final docs = data['documents'];
        if (docs is List) {
          for (final doc in docs) {
            if (doc is Map) {
              final docType = doc['document_type'] ?? doc['documentType'];
              final number = doc['number'];
              if (docType is String && number is String) {
                recordDocNumber(docType, number);
              }
            }
          }
        }
      }

      if (hasConflict) {
        return 'تم اكتشاف تعارض في بصمة حدث أثناء المصالحة السحابية. يبقى الفرع في وضع القراءة فقط حتى المراجعة.';
      }

      final issuedDocs = await (_db.select(_db.issuedDocumentNumbers)
            ..where((tbl) => tbl.merchantId.equals(merchantId)))
          .get();
      for (final issued in issuedDocs) {
        recordDocNumber(issued.documentType, issued.number);
      }

      final localSeqRow = await (_db.select(_db.postingDeviceSequences)
            ..where(
              (tbl) =>
                  tbl.merchantId.equals(merchantId) &
                  tbl.deviceId.equals(activeDevice.id) &
                  tbl.writerEpoch.equals(activeEpoch),
            ))
          .getSingleOrNull();
      final targetSequence = [
        localSeqRow?.lastSequence ?? 0,
        watermark?.serverLastSequence ?? 0,
        status?.lastSequence ?? 0,
        maxPulledSequence,
      ].reduce((a, b) => a > b ? a : b);
      if (activeEpoch > 0 && targetSequence > 0) {
        await _db
            .into(_db.postingDeviceSequences)
            .insertOnConflictUpdate(
              PostingDeviceSequencesCompanion.insert(
                merchantId: merchantId,
                deviceId: activeDevice.id,
                writerEpoch: activeEpoch,
                lastSequence: targetSequence,
              ),
            );
      }

      for (final entry in docNumberMax.entries) {
        final (docType, epoch) = entry.key;
        final minLastNumber = entry.value;
        final existingCounter = await (_db.select(_db.documentCounters)
              ..where(
                (tbl) =>
                    tbl.merchantId.equals(merchantId) &
                    tbl.branchId.equals(activeBranchId) &
                    tbl.documentType.equals(docType) &
                    tbl.writerEpoch.equals(epoch),
              ))
            .getSingleOrNull();
        if (existingCounter == null ||
            existingCounter.lastNumber < minLastNumber) {
          await _db
              .into(_db.documentCounters)
              .insertOnConflictUpdate(
                DocumentCountersCompanion.insert(
                  merchantId: merchantId,
                  branchId: activeBranchId,
                  documentType: docType,
                  writerEpoch: epoch,
                  lastNumber: minLastNumber,
                ),
              );
        }
      }

      final fkViolations =
          await _db.customSelect('PRAGMA foreign_key_check').get();
      if (fkViolations.isNotEmpty) {
        return 'فشل التحقق من سلامة علاقات قاعدة البيانات بعد الاستعادة.';
      }

      await _savePullCursor(
        merchantId,
        activeBranchId,
        SyncScope.posting,
        pulled.nextCursor,
      );
      await _writeMeta(_metaRestoreReconciliationRequired, 'false');
      await _writeMeta(_metaLastReconciledAt, now.toIso8601String());
      return null;
    });
    return conflictError;
  }

  Future<({List<SyncRemoteUpdate> updates, String? nextCursor})>
  _pullAllPostingUpdates(
    CloudSyncClient client,
    String merchantId,
    String branchId,
  ) async {
    final paged = client is PagedDeltaClient
        ? client as PagedDeltaClient
        : null;
    if (paged == null) {
      final delta = await client.pullDelta(
        merchantId: merchantId,
        branchId: branchId,
        after: null,
        scope: SyncScope.posting,
      );
      return (updates: delta.updates, nextCursor: delta.nextCursor);
    }
    final updates = <SyncRemoteUpdate>[];
    String? after;
    String? lastCursor;
    for (var pages = 0; pages < _maxDeltaPages; pages++) {
      final page = await paged.pullDeltaPage(
        merchantId: merchantId,
        branchId: branchId,
        after: after,
        scope: SyncScope.posting,
      );
      updates.addAll(page.updates);
      lastCursor = page.nextCursor;
      if (page.updates.isEmpty || lastCursor == null || lastCursor == after) {
        break;
      }
      after = lastCursor;
    }
    return (updates: updates, nextCursor: lastCursor);
  }

  String _hexEncode(String value) => utf8
      .encode(value)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  String? _payloadHash(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        final hash = decoded['payload_hash'];
        if (hash is String && hash.isNotEmpty) return hash;
      }
    } catch (_) {
      // Legacy non-JSON or unsealed payloads carry no bundle hash.
    }
    return null;
  }

  Future<({int applied, String? error})> _pullScope(
    CloudSyncClient client,
    String merchantId,
    String? branchId,
    SyncScope scope,
  ) async {
    final failureMessage = scope == SyncScope.control
        ? 'تعذّر تطبيق تحديثات المزامنة الواردة.'
        : 'تعذّر تحديث مؤشر حزم الترحيل.';
    final paged = client is PagedDeltaClient
        ? client as PagedDeltaClient
        : null;
    if (paged == null) {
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
        return (applied: 0, error: failureMessage);
      }
    }

    var after = await _readPullCursor(merchantId, branchId, scope);
    var appliedTotal = 0;
    try {
      for (var pages = 0; pages < _maxDeltaPages; pages++) {
        final delta = await paged.pullDeltaPage(
          merchantId: merchantId,
          branchId: branchId,
          after: after,
          scope: scope,
        );
        // Each committed page advances the cursor in the same local
        // transaction as its applied updates. A failure leaves that page's
        // cursor untouched while previously committed pages stay durable.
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
        appliedTotal += applied;
        final next = delta.nextCursor;
        if (delta.updates.isEmpty || next == null || next == after) break;
        after = next;
      }
      return (applied: appliedTotal, error: null);
    } catch (_) {
      return (applied: appliedTotal, error: failureMessage);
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
      final serverTime = result.serverTime;
      if (serverTime != null) {
        await _updateTrustedServerTime(serverTime);
      }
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
    List<SyncOutboxEntry> entries, {
    bool recovery = false,
  }) async {
    final events = entries.map(SyncEvent.fromEntry).toList();
    final sentIds = events.map((event) => event.id);
    try {
      final SyncPushResult response;
      if (recovery) {
        if (client is! RecoveryTransport) return null;
        response = await (client as RecoveryTransport).pushRecoveryEvents(
          events,
        );
      } else {
        response = await client.pushEvents(events);
      }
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
      case ('approval_request', 'decision'):
        final status = update.data['status'];
        const resolved = {
          'approved',
          'approvedLocally',
          'emergencyOverride',
          'rejected',
          'expired',
          'cancelled',
        };
        if (status is! String || !resolved.contains(status)) {
          throw const FormatException('Unsupported approval decision');
        }
        final note = update.data['decision_notes'] ?? update.data['reason'];
        final reviewerId = update.data['reviewer_id'];
        final reviewerDeviceId = update.data['reviewer_device_id'];
        final emergency = update.data['emergency_override'] == true;
        final rawResolvedAt = update.data['resolved_at'];
        final resolvedAt = rawResolvedAt is String
            ? DateTime.tryParse(rawResolvedAt) ?? update.timestamp
            : update.timestamp;
        return (_db.update(_db.approvalRequests)..where(
              (row) =>
                  _scope(row.merchantId, row.branchId, merchantId, branchId) &
                  row.id.equals(update.entityId) &
                  row.status.equals('pending'),
            ))
            .write(
              ApprovalRequestsCompanion(
                status: Value(status),
                approvedByUserId: reviewerId is String && reviewerId.isNotEmpty
                    ? Value(reviewerId)
                    : const Value.absent(),
                reviewerDeviceId:
                    reviewerDeviceId is String && reviewerDeviceId.isNotEmpty
                    ? Value(reviewerDeviceId)
                    : const Value.absent(),
                emergencyOverride: Value(emergency),
                reason: Value(note is String ? note : null),
                resolvedAt: Value(resolvedAt),
              ),
            );

      case ('user', 'revocation'):
      case ('user', 'upsert'):
        return _applyUserControl(update, merchantId, branchId);

      case ('user_membership', 'upsert'):
      case ('user_membership', 'revocation'):
        return _applyMembershipControl(update, merchantId);

      case ('policy', 'upsert'):
        return _applyPolicyControl(update, merchantId);

      case ('recovery_import', 'upsert'):
        return _applyRecoveryImportControl(update, merchantId);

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

  // ---------------------------------------------------------------------------
  // Trusted sync reference and control-plane application.
  // ---------------------------------------------------------------------------

  Future<String?> _readMeta(String key) async {
    final row = await (_db.select(_db.syncMeta)
          ..where((tbl) => tbl.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeMeta(String key, String value) async {
    await _db
        .into(_db.syncMeta)
        .insertOnConflictUpdate(
          SyncMetaCompanion.insert(
            key: key,
            value: value,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<DeviceSyncStatus?> _refreshDeviceStatus(CloudSyncClient client) async {
    if (client is! DeviceStatusClient) return null;
    final DeviceSyncStatus? status;
    try {
      status = await (client as DeviceStatusClient).fetchDeviceStatus();
    } catch (_) {
      return null;
    }
    if (status == null) return null;
    await _writeMeta(_metaDeviceStatus, jsonEncode(status.toJson()));
    await _updateTrustedServerTime(status.serverTime);
    if (status.lastSyncAt != null) {
      await _writeMeta(
        _metaLastSyncAt,
        status.lastSyncAt!.toUtc().toIso8601String(),
      );
    }
    await _writeMeta(_metaLastSequence, '${status.lastSequence}');
    final knownPolicy =
        int.tryParse(await _readMeta(_metaPolicyVersion) ?? '') ?? 0;
    if (status.policyVersion > knownPolicy) {
      await _writeMeta(_metaPolicyVersion, '${status.policyVersion}');
    }
    return status;
  }

  Future<void> _updateTrustedServerTime(DateTime serverTime) async {
    final incoming = serverTime.toUtc();
    final previousRaw = await _readMeta(_metaServerTime);
    final previous =
        previousRaw == null ? null : DateTime.tryParse(previousRaw)?.toUtc();
    final trusted =
        previous != null && previous.isAfter(incoming) ? previous : incoming;
    final now = DateTime.now().toUtc();
    final rolledBack = now.isBefore(trusted.subtract(_clockTolerance));
    await _writeMeta(_metaServerTime, trusted.toIso8601String());
    await _writeMeta(_metaClockRollback, rolledBack ? 'true' : 'false');
  }

  Future<bool> _recoveryRequired(DeviceSyncStatus? status) async {
    if (status != null) {
      return status.recoveryAllowed || !status.isActiveWriter;
    }
    final stored = await _readMeta(_metaDeviceStatus);
    if (stored == null) return false;
    try {
      final parsed = DeviceSyncStatus.fromJson(
        Map<String, dynamic>.from(jsonDecode(stored) as Map),
      );
      return parsed.recoveryAllowed || !parsed.isActiveWriter;
    } catch (_) {
      return false;
    }
  }

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  DateTime? _parseDate(Object? value) {
    if (value is DateTime) return value.toUtc();
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim())?.toUtc();
    }
    return null;
  }

  bool _sameInstant(DateTime? a, DateTime? b) => a == null
      ? b == null
      : b != null && a.toUtc().isAtSameMomentAs(b.toUtc());

  String? _actorIdFromPayloadMap(Map<String, dynamic> payload) {
    for (final key in const [
      'actorId',
      'actor_id',
      'requestedByUserId',
      'requested_by_user_id',
      'createdByUserId',
      'created_by_user_id',
      'cashierId',
      'cashier_id',
    ]) {
      final value = payload[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  String? _actorIdFromPayloadString(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) return _actorIdFromPayloadMap(decoded);
    } catch (_) {
      // Legacy free-form payloads carry no identifiable actor.
    }
    return null;
  }

  int? _payloadSequence(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        return _asInt(decoded['device_sequence']);
      }
    } catch (_) {
      // Ignore malformed legacy payloads.
    }
    return null;
  }

  bool _payloadMentionsBranch(Map<String, dynamic> data, String branchId) {
    final primary = data['branch_id'] ?? data['branchId'];
    if (primary is String && primary == branchId) return true;
    final branches = data['branch_ids'] ?? data['branchIds'];
    return branches is List && branches.contains(branchId);
  }

  Expression<bool> _userControlScope(
    $UsersTable row,
    String merchantId,
    String? branchId,
    Map<String, dynamic> data,
  ) {
    final base = _scope(row.merchantId, row.branchId, merchantId, branchId);
    if (branchId == null || !_payloadMentionsBranch(data, branchId)) {
      return base;
    }
    // Server staff events are broadcast to every branch membership; a member
    // whose primary row branch differs still belongs to this branch session.
    return row.merchantId.equals(merchantId);
  }

  Future<int> _applyUserControl(
    SyncRemoteUpdate update,
    String merchantId,
    String? branchId,
  ) async {
    final data = update.data;
    final payloadUserId = data['user_id'];
    if (payloadUserId is String &&
        payloadUserId.isNotEmpty &&
        payloadUserId != update.entityId) {
      throw const FormatException('Staff control event identity mismatch');
    }
    final existing = await (_db.select(_db.users)..where(
          (row) =>
              row.id.equals(update.entityId) &
              row.merchantId.equals(merchantId) &
              _userControlScope(row, merchantId, branchId, data),
        ))
        .getSingleOrNull();
    if (existing == null) return 0;

    final incomingVersion = _asInt(data['policy_version']);
    if (incomingVersion != null && incomingVersion < existing.policyVersion) {
      return 0;
    }

    final disabling =
        update.action == 'revocation' ||
        data['status'] == 'disabled' ||
        data['is_active'] == false;
    var nextActive = existing.isActive;
    if (disabling) {
      nextActive = false;
    } else if (data['is_active'] is bool) {
      nextActive = data['is_active'] as bool;
    } else if (data['status'] is String) {
      nextActive = data['status'] == 'active';
    }

    final hasDisabledKey = data.containsKey('disabled_at');
    DateTime? nextDisabledAt = existing.disabledAt;
    if (nextActive) {
      nextDisabledAt = hasDisabledKey ? _parseDate(data['disabled_at']) : null;
    } else if (hasDisabledKey) {
      nextDisabledAt = _parseDate(data['disabled_at']) ?? existing.disabledAt;
    }

    var nextName = existing.name;
    if (data.containsKey('name')) {
      final rawName = data['name'];
      if (rawName is! String) {
        throw const FormatException('Unsupported staff name');
      }
      if (rawName.trim().isNotEmpty) nextName = rawName;
    }
    var nextRole = existing.role;
    if (data.containsKey('role')) {
      final rawRole = data['role'];
      if (rawRole is! String ||
          !const {
            'owner',
            'manager',
            'cashier',
            'accountant',
            'viewer',
          }.contains(rawRole)) {
        throw const FormatException('Unsupported staff role');
      }
      nextRole = rawRole;
    }
    final nextPolicyVersion =
        incomingVersion != null && incomingVersion > existing.policyVersion
        ? incomingVersion
        : existing.policyVersion;

    final changed =
        existing.isActive != nextActive ||
        !_sameInstant(existing.disabledAt, nextDisabledAt) ||
        existing.name != nextName ||
        existing.role != nextRole ||
        existing.policyVersion != nextPolicyVersion;
    if (!changed) {
      if (disabling) {
        await _markRevocationWindow(
          existing.id,
          nextDisabledAt,
          fallback: update.timestamp,
          merchantId: merchantId,
        );
        _onEmployeeDisabled?.call(existing.id);
      }
      return 0;
    }

    final affected = await (_db.update(_db.users)..where(
          (row) =>
              row.id.equals(existing.id) & row.merchantId.equals(merchantId),
        ))
        .write(
          UsersCompanion(
            isActive: Value(nextActive),
            disabledAt: Value(nextDisabledAt),
            name: Value(nextName),
            role: Value(nextRole),
            policyVersion: Value(nextPolicyVersion),
          ),
        );
    if (disabling) {
      await _markRevocationWindow(
        existing.id,
        nextDisabledAt,
        fallback: update.timestamp,
        merchantId: merchantId,
      );
      _onEmployeeDisabled?.call(existing.id);
    }
    return affected;
  }

  Future<void> _markRevocationWindow(
    String userId,
    DateTime? disabledAt, {
    required DateTime fallback,
    required String merchantId,
  }) async {
    final lastSyncRaw = await _readMeta(_metaLastSyncAt);
    final lastSequenceRaw = await _readMeta(_metaLastSequence);
    final rollback = await _readMeta(_metaClockRollback) == 'true';
    final lastSyncAt =
        lastSyncRaw == null ? null : DateTime.tryParse(lastSyncRaw)?.toUtc();
    final lastSequence = int.tryParse(lastSequenceRaw ?? '') ?? 0;
    final marker = (disabledAt ?? fallback).toUtc();

    final rows = await (_db.select(_db.syncOutbox)..where(
          (tbl) =>
              tbl.merchantId.equals(merchantId) &
              tbl.status.isIn(_unfinishedStatuses),
        ))
        .get();
    for (final row in rows) {
      final actor = row.actorId ?? _actorIdFromPayloadString(row.payload);
      if (actor != userId) continue;
      final sequence = _payloadSequence(row.payload);
      // Device timestamps alone cannot prove the window. Only a sequence
      // already durably accepted by the server before disabled_at is treated
      // as certain; everything else is retained and marked for owner review.
      final provenBefore =
          disabledAt != null &&
          lastSyncAt != null &&
          lastSequence > 0 &&
          sequence != null &&
          sequence <= lastSequence &&
          !lastSyncAt.isAfter(disabledAt.toUtc()) &&
          !rollback;
      final uncertain = !provenBefore;
      await (_db.update(_db.syncOutbox)..where(
            (tbl) => tbl.id.equals(row.id),
          ))
          .write(
            SyncOutboxCompanion(
              actorId: row.actorId == null ? Value(userId) : const Value.absent(),
              revocationWindow: Value(marker),
              windowUncertain: Value(uncertain),
              windowNote: Value(
                uncertain
                    ? 'نافذة إلغاء غير مؤكدة — تحتاج مراجعة المالك'
                    : 'عملية موثقة قبل الإلغاء — تحتاج مراجعة المالك',
              ),
            ),
          );
    }
  }

  Future<int> _applyMembershipControl(
    SyncRemoteUpdate update,
    String merchantId,
  ) async {
    final data = update.data;
    final rawUserId = data['user_id'];
    final userId = rawUserId is String && rawUserId.isNotEmpty
        ? rawUserId
        : update.entityId;
    final rawBranches = data['branch_ids'];
    if (rawBranches != null &&
        (rawBranches is! List || rawBranches.any((branch) => branch is! String))) {
      throw const FormatException('Invalid staff membership branches');
    }
    final branchIds = rawBranches is List
        ? rawBranches
              .cast<String>()
              .where((branch) => branch.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    final active = update.action == 'revocation'
        ? false
        : (data['active'] is bool ? data['active'] as bool : true);
    final version = _asInt(data['policy_version']) ?? 1;
    final updatedAt = _parseDate(data['updated_at']) ?? update.timestamp.toUtc();
    final key = 'membership:$merchantId:$userId';
    final existingRaw = await _readMeta(key);
    if (existingRaw != null) {
      try {
        final existing = jsonDecode(existingRaw) as Map<String, dynamic>;
        final existingVersion = _asInt(existing['policy_version']) ?? 0;
        if (version < existingVersion) return 0;
      } catch (_) {
        // Replace unreadable metadata with the validated server snapshot.
      }
    }
    final value = jsonEncode({
      'user_id': userId,
      'branch_ids': branchIds,
      'active': active,
      'policy_version': version,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    });
    if (existingRaw == value) return 0;
    await _writeMeta(key, value);
    // Mirror explicit memberships into user_branch_memberships for any user
    // already provisioned locally; missing rows never grant implicit access.
    final userExists = await (_db.select(_db.users)
          ..where((u) => u.id.equals(userId) & u.merchantId.equals(merchantId)))
        .getSingleOrNull();
    if (userExists != null) {
      await (_db.delete(_db.userBranchMemberships)
            ..where(
              (m) => m.userId.equals(userId) & m.merchantId.equals(merchantId),
            ))
          .go();
      if (active && branchIds.isNotEmpty) {
        final localBranches = await (_db.select(_db.branches)
              ..where(
                (b) =>
                    b.merchantId.equals(merchantId) & b.id.isIn(branchIds),
              ))
            .get();
        for (final branch in localBranches) {
          await _db
              .into(_db.userBranchMemberships)
              .insertOnConflictUpdate(
                UserBranchMembershipsCompanion.insert(
                  userId: userId,
                  merchantId: merchantId,
                  branchId: branch.id,
                  createdAt: Value(updatedAt),
                ),
              );
        }
      }
    }
    return 1;
  }

  Future<int> _applyRecoveryImportControl(
    SyncRemoteUpdate update,
    String merchantId,
  ) async {
    final key = 'recovery_import:$merchantId:${update.entityId}';
    final serialized = jsonEncode({
      ...update.data,
      'event_id': update.id,
      'received_at': update.timestamp.toUtc().toIso8601String(),
    });
    final existing = await _readMeta(key);
    if (existing == serialized) return 0;
    await _writeMeta(key, serialized);
    return 1;
  }

  Future<int> _applyPolicyControl(
    SyncRemoteUpdate update,
    String merchantId,
  ) async {
    final data = update.data;
    final version = _asInt(data['policy_version']);
    if (version == null || version <= 0) {
      throw const FormatException('Invalid policy version');
    }
    final key = 'policy:$merchantId:${update.entityId}';
    final existingRaw = await _readMeta(key);
    if (existingRaw != null) {
      try {
        final existing = jsonDecode(existingRaw) as Map<String, dynamic>;
        final existingVersion = _asInt(existing['policy_version']) ?? 0;
        if (version < existingVersion) return 0;
        if (version == existingVersion &&
            jsonEncode(data) == jsonEncode(existing)) {
          return 0;
        }
      } catch (_) {
        // Replace unreadable metadata with the validated server snapshot.
      }
    }
    final snapshot = <String, dynamic>{
      ...data,
      'policy_version': version,
      'updated_at':
          data['updated_at'] ?? update.timestamp.toUtc().toIso8601String(),
    };
    await _writeMeta(key, jsonEncode(snapshot));
    final knownPolicy =
        int.tryParse(await _readMeta(_metaPolicyVersion) ?? '') ?? 0;
    if (version > knownPolicy) {
      await _writeMeta(_metaPolicyVersion, '$version');
    }
    final role = data['role'];
    final staffId = data['staff_id'];
    final limits = data['limits'];
    if (staffId == null && role is String && limits is Map) {
      await _applyRolePolicyLimits(
        merchantId,
        role,
        limits,
        version,
        _parseDate(data['updated_at']) ?? update.timestamp.toUtc(),
      );
    }
    return 1;
  }

  Future<void> _applyRolePolicyLimits(
    String merchantId,
    String roleName,
    Map limits,
    int version,
    DateTime updatedAt,
  ) async {
    if (!const {
      'owner',
      'manager',
      'cashier',
      'accountant',
      'viewer',
    }.contains(roleName)) {
      return;
    }
    int? intLimit(String camel, String snake) =>
        _asInt(limits[camel] ?? limits[snake]);
    bool? boolLimit(String camel, String snake) {
      final value = limits[camel] ?? limits[snake];
      return value is bool ? value : null;
    }

    final discount = intLimit('maxDiscountPercent', 'max_discount_percent');
    final refund = intLimit('maxRefundAmountCents', 'max_refund_amount_cents');
    final expense =
        intLimit('maxExpenseAmountCents', 'max_expense_amount_cents');
    final shift =
        intLimit('maxShiftVarianceCents', 'max_shift_variance_cents');
    final emergency =
        intLimit('emergencyManagerCapPercent', 'emergency_manager_cap_percent');
    final editPrice = boolLimit('canEditPrice', 'can_edit_price');
    final cancelInvoice = boolLimit('canCancelInvoice', 'can_cancel_invoice');
    if ([
      discount,
      refund,
      expense,
      shift,
      emergency,
      editPrice,
      cancelInvoice,
    ].every((value) => value == null)) {
      return;
    }

    final existing = await (_db.select(_db.policyLimits)..where(
          (row) =>
              row.merchantId.equals(merchantId) & row.role.equals(roleName),
        ))
        .getSingleOrNull();
    final revision = 'sync-$version:$roleName';
    if (existing != null) {
      await (_db.update(_db.policyLimits)..where(
            (row) => row.id.equals(existing.id),
          ))
          .write(
            PolicyLimitsCompanion(
              maxDiscountPercent: discount == null
                  ? const Value.absent()
                  : Value(discount),
              maxRefundAmountCents: refund == null
                  ? const Value.absent()
                  : Value(refund),
              maxExpenseAmountCents: expense == null
                  ? const Value.absent()
                  : Value(expense),
              maxShiftVarianceCents: shift == null
                  ? const Value.absent()
                  : Value(shift),
              emergencyManagerCapPercent: emergency == null
                  ? const Value.absent()
                  : Value(emergency),
              canEditPrice: editPrice == null
                  ? const Value.absent()
                  : Value(editPrice),
              canCancelInvoice: cancelInvoice == null
                  ? const Value.absent()
                  : Value(cancelInvoice),
              updatedAt: Value(updatedAt),
              revision: Value(revision),
            ),
          );
      return;
    }
    final defaults = PolicyLimit.defaultsFor(
      merchantId: merchantId,
      role: UserRole.fromString(roleName),
    );
    await _db
        .into(_db.policyLimits)
        .insert(
          PolicyLimitsCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            role: roleName,
            maxDiscountPercent: Value(discount ?? defaults.maxDiscountPercent),
            maxRefundAmountCents: Value(
              refund ?? defaults.maxRefundAmount.minorUnits,
            ),
            maxExpenseAmountCents: Value(
              expense ?? defaults.maxExpenseAmount.minorUnits,
            ),
            maxShiftVarianceCents: Value(
              shift ?? defaults.maxShiftVariance.minorUnits,
            ),
            emergencyManagerCapPercent: Value(
              emergency ?? defaults.emergencyManagerCapPercent,
            ),
            canEditPrice: Value(editPrice ?? defaults.canEditPrice),
            canCancelInvoice: Value(
              cancelInvoice ?? defaults.canCancelInvoice,
            ),
            updatedAt: Value(updatedAt),
            revision: Value(revision),
          ),
        );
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
