import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/branch_membership.dart';
import 'canonical_json.dart';
import 'posting_context.dart';

class PostingGateway {
  /// [onPosted] receives the action of every event that was newly committed,
  /// once its transaction has closed. A replayed request does not call it.
  PostingGateway(this._db, this._authority, {this._onPosted});

  final AppDatabase _db;
  final PostingAuthority _authority;
  final void Function(String action)? _onPosted;

  /// The callback must await database operations and avoid external side effects.
  Future<PostingReceipt> post(
    PostingRequest request,
    Future<PostingCommit> Function(PostingContext) apply,
  ) async {
    final sessionId = request.sessionId ?? _authority.captureSession();
    return _post(request, sessionId, apply);
  }

  Future<PostingReceipt> _post(
    PostingRequest request,
    String sessionId,
    Future<PostingCommit> Function(PostingContext) apply,
  ) async {
    var committed = false;
    final receipt = await _commit(request, sessionId, apply, () {
      committed = true;
    });
    if (committed) _onPosted?.call(request.action);
    return receipt;
  }

  Future<PostingReceipt> _commit(
    PostingRequest request,
    String sessionId,
    Future<PostingCommit> Function(PostingContext) apply,
    void Function() onCommitted,
  ) => _db.transaction(() async {
    _requireText([request.transactionId, request.action, request.payloadHash]);
    final context = await _authority.resolve(request, sessionId);
    _requireText([
      context.merchantId,
      context.branchId,
      context.deviceId,
      context.actorId,
      context.sessionId,
    ]);
    if (context.writerEpoch <= 0) throw StateError('Invalid writer epoch');
    await _validateScope(context);
    final existing =
        await (_db.select(_db.postingReceipts)..where(
              (r) =>
                  r.merchantId.equals(context.merchantId) &
                  r.transactionId.equals(request.transactionId),
            ))
            .getSingleOrNull();
    if (existing != null) {
      if (existing.branchId != context.branchId ||
          existing.deviceId != context.deviceId ||
          existing.writerEpoch != context.writerEpoch ||
          existing.actorId != context.actorId ||
          existing.action != request.action ||
          existing.payloadHash != request.payloadHash ||
          existing.approvalId != request.approvalId) {
        throw StateError('Transaction identity conflicts with stored receipt');
      }
      final receipt = await _receipt(
        context.merchantId,
        request.transactionId,
        existing.eventId,
      );
      _authority.verifyCurrentSession(context);
      return receipt;
    }
    await _authority.authorize(request, context);
    var active = true;
    var position = 0;
    final scoped = context.withAllocator((type, id) async {
      if (!active) throw StateError('Posting transaction has ended');
      _requireText([type, id]);
      return _allocate(context, request, type, id, position++);
    });
    late PostingCommit commit;
    try {
      commit = await apply(scoped);
    } finally {
      active = false;
    }
    final eventId = const Uuid().v4();
    final receipt = await _receipt(
      context.merchantId,
      request.transactionId,
      eventId,
    );
    final sequence = await _nextSequence(context);
    final now = DateTime.now().toUtc();
    final documents = receipt.documents.map((d) => d.toJson()).toList();
    final effects = jsonSafeValue(commit.effects);
    final bundle = <String, Object?>{
      'schema_version': 2,
      'event_id': eventId,
      'transaction_id': request.transactionId,
      'merchant_id': context.merchantId,
      'branch_id': context.branchId,
      'device_id': context.deviceId,
      'writer_epoch': context.writerEpoch,
      'device_sequence': sequence,
      'actor_id': context.actorId,
      'session_id': context.sessionId,
      'shift_id': context.shiftId,
      'action': request.action,
      'request_hash': request.payloadHash,
      'approval_id': request.approvalId,
      'dependencies': commit.dependencies,
      'documents': documents,
      'effects': effects,
      'effective_at': (commit.effectiveAt ?? now).toUtc().toIso8601String(),
      'recorded_at': now.toIso8601String(),
    };
    bundle['payload_hash'] = bundleContentHash(bundle);
    final payload = canonicalJson(bundle);
    await _db
        .into(_db.postingReceipts)
        .insert(
          PostingReceiptsCompanion.insert(
            merchantId: context.merchantId,
            transactionId: request.transactionId,
            branchId: context.branchId,
            deviceId: context.deviceId,
            writerEpoch: context.writerEpoch,
            actorId: context.actorId,
            action: request.action,
            payloadHash: request.payloadHash,
            approvalId: Value(request.approvalId),
            eventId: eventId,
          ),
        );
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: const Uuid().v4(),
            merchantId: context.merchantId,
            branchId: Value(context.branchId),
            userId: Value(context.actorId),
            action: request.action,
            entityType: postingBundleEntityType,
            entityId: request.transactionId,
            detailsJson: Value(payload),
            createdAt: Value(now),
          ),
        );
    await _db
        .into(_db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: eventId,
            merchantId: context.merchantId,
            branchId: Value(context.branchId),
            entityType: postingBundleEntityType,
            entityId: request.transactionId,
            operation: 'insert',
            payload: payload,
            version: const Value(2),
            createdAt: now,
          ),
        );
    _authority.verifyCurrentSession(context);
    onCommitted();
    return receipt;
  });

  void _requireText(List<String> values) {
    if (values.any((value) => value.trim().isEmpty)) {
      throw StateError('Posting identity is incomplete');
    }
  }

  Future<void> _validateScope(PostingContext c) async {
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM merchants m '
          'JOIN branches b ON b.merchant_id = m.id '
          'JOIN devices d ON d.merchant_id = m.id AND d.branch_id = b.id '
          'JOIN users u ON u.merchant_id = m.id '
          'WHERE m.id = ? AND b.id = ? AND b.status = ? '
          'AND d.id = ? AND d.is_active = 1 '
          'AND u.id = ? AND u.is_active = 1 AND u.role != \'viewer\' '
          // Same membership rule as the posting authorizer: a member of this
          // branch posts here whether or not it is their primary branch.
          'AND ${branchMembershipSql(user: 'u', branch: 'b.id', merchant: 'u.merchant_id')}',
          variables: [
            Variable.withString(c.merchantId),
            Variable.withString(c.branchId),
            Variable.withString('active'),
            Variable.withString(c.deviceId),
            Variable.withString(c.actorId),
          ],
        )
        .get();
    if (rows.isEmpty) throw StateError('Inactive or invalid posting scope');
  }

  Future<PostingReceipt> _receipt(
    String merchantId,
    String transactionId,
    String eventId,
  ) async {
    final rows =
        await (_db.select(_db.issuedDocumentNumbers)
              ..where(
                (d) =>
                    d.merchantId.equals(merchantId) &
                    d.transactionId.equals(transactionId),
              )
              ..orderBy([(d) => OrderingTerm.asc(d.position)]))
            .get();
    return PostingReceipt(
      transactionId: transactionId,
      eventId: eventId,
      documents: List.unmodifiable(
        rows.map(
          (row) => PostedDocument(
            documentType: row.documentType,
            documentId: row.documentId,
            number: row.number,
          ),
        ),
      ),
    );
  }

  Future<String> _allocate(
    PostingContext c,
    PostingRequest request,
    String type,
    String id,
    int position,
  ) async {
    String candidate;
    do {
      final counters = await _db.customWriteReturning(
        'INSERT INTO document_counters (merchant_id, branch_id, document_type, writer_epoch, last_number) VALUES (?, ?, ?, ?, 1) ON CONFLICT (merchant_id, branch_id, document_type, writer_epoch) DO UPDATE SET last_number = last_number + 1 RETURNING last_number',
        variables: [
          Variable.withString(c.merchantId),
          Variable.withString(c.branchId),
          Variable.withString(type),
          Variable.withInt(c.writerEpoch),
        ],
        updates: {_db.documentCounters},
      );
      final number = counters.single.read<int>('last_number');
      String hex(String value) => utf8
          .encode(value)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      candidate = 'P-${hex(c.branchId)}-${hex(type)}-${c.writerEpoch}-$number';
      final conflicts = await _db
          .customSelect(
            'SELECT 1 FROM issued_document_numbers WHERE merchant_id = ? AND number = ? UNION ALL SELECT 1 FROM sales WHERE merchant_id = ? AND invoice_number = ? UNION ALL SELECT 1 FROM purchases WHERE merchant_id = ? AND invoice_number = ? LIMIT 1',
            variables: [
              Variable.withString(c.merchantId),
              Variable.withString(candidate),
              Variable.withString(c.merchantId),
              Variable.withString(candidate),
              Variable.withString(c.merchantId),
              Variable.withString(candidate),
            ],
          )
          .get();
      if (conflicts.isEmpty) break;
    } while (true);
    await _db
        .into(_db.issuedDocumentNumbers)
        .insert(
          IssuedDocumentNumbersCompanion.insert(
            merchantId: c.merchantId,
            number: candidate,
            documentType: type,
            documentId: id,
            transactionId: request.transactionId,
            position: position,
          ),
        );
    return candidate;
  }

  Future<int> _nextSequence(PostingContext c) => allocateDeviceSequence(
    _db,
    merchantId: c.merchantId,
    deviceId: c.deviceId,
    writerEpoch: c.writerEpoch,
  );
}

/// Allocates the next device sequence for one writer epoch.
///
/// Inside a transaction it commits or rolls back with the posting it belongs
/// to, so the server only ever sees gapless, strictly increasing sequences.
Future<int> allocateDeviceSequence(
  AppDatabase db, {
  required String merchantId,
  required String deviceId,
  required int writerEpoch,
}) async {
  final rows = await db.customWriteReturning(
    'INSERT INTO posting_device_sequences (merchant_id, device_id, writer_epoch, last_sequence) VALUES (?, ?, ?, 1) ON CONFLICT (merchant_id, device_id, writer_epoch) DO UPDATE SET last_sequence = last_sequence + 1 RETURNING last_sequence',
    variables: [
      Variable.withString(merchantId),
      Variable.withString(deviceId),
      Variable.withInt(writerEpoch),
    ],
    updates: {db.postingDeviceSequences},
  );
  return rows.single.read<int>('last_sequence');
}
