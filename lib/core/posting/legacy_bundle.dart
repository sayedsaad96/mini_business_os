import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'canonical_json.dart';

/// Transport contract for outbox rows the posting gateway did not produce.
///
/// The server accepts posting bundles only. Party master data, manual stock
/// movements, expense records and decision trails are therefore carried inside
/// a bundle envelope that keeps the original event identity, so nothing that
/// was committed locally is ever dropped from the queue. Each entity type has
/// exactly one action on the wire; a type without an entry falls back to a
/// derived action instead of being rejected.
const legacyBundleActions = <String, String>{
  'customer': 'customer.save',
  'supplier': 'supplier.save',
  'stock_movement': 'stock.movement.record',
  'expense': 'expense.legacy_record',
  'sale': 'sale.legacy_record',
  'approval_request': 'approval.emergency_override',
  'decision_resolution': 'owner.decision.resolution',
  'product': 'product.save',
  'category': 'category.save',
  'unit': 'unit.save',
  'money_account': 'money_account.save',
  'payment_schedule': 'payment_schedule.save',
};

/// The bundle action that carries an outbox row of [entityType] on [operation].
String legacyBundleAction(String entityType, String operation) {
  final known = legacyBundleActions[entityType.trim()];
  if (known != null) return known;
  String part(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final type = part(entityType);
  final verb = part(operation);
  return verb.isEmpty ? 'legacy.$type' : 'legacy.$type.$verb';
}

/// Wraps one non-bundle outbox row in the posting bundle envelope.
///
/// [eventId] is the queue row id, so a retry after a lost acknowledgement is
/// the same event on the server and is acknowledged once. The original row is
/// carried verbatim under `effects.record` with its type, id and operation.
Map<String, Object?> legacyPostingBundle({
  required String eventId,
  required String merchantId,
  required String branchId,
  required String deviceId,
  required int writerEpoch,
  required int deviceSequence,
  required String actorId,
  required String entityType,
  required String entityId,
  required String operation,
  required String legacyPayload,
  required DateTime effectiveAt,
  required DateTime recordedAt,
}) {
  Object? record;
  try {
    record = jsonDecode(legacyPayload);
  } on FormatException {
    record = {'raw': legacyPayload};
  }
  return <String, Object?>{
    'schema_version': 2,
    'event_id': eventId,
    'transaction_id': '$entityType:$operation:$entityId',
    'merchant_id': merchantId,
    'branch_id': branchId,
    'device_id': deviceId,
    'writer_epoch': writerEpoch,
    'device_sequence': deviceSequence,
    'actor_id': actorId,
    'session_id': null,
    'action': legacyBundleAction(entityType, operation),
    // Binds the envelope to the exact bytes the application committed, so a
    // changed payload under the same event id is an identity conflict there.
    'request_hash': sha256.convert(utf8.encode(legacyPayload)).toString(),
    'approval_id': null,
    'dependencies': const <String>[],
    'documents': const <Object?>[],
    'effects': <String, Object?>{
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'record': jsonSafeValue(record),
    },
    'effective_at': effectiveAt.toUtc().toIso8601String(),
    'recorded_at': recordedAt.toUtc().toIso8601String(),
  };
}

/// Serializes [bundle] the way the posting gateway stores it in the outbox:
/// canonical JSON with the content hash inside the payload.
String sealedBundlePayload(Map<String, Object?> bundle) =>
    canonicalJson({...bundle, 'payload_hash': bundleContentHash(bundle)});

/// The device sequence a bundle row carries, or null for a non-bundle row.
int? bundleDeviceSequence(String payload) {
  try {
    final decoded = jsonDecode(payload);
    if (decoded is Map<String, dynamic>) {
      final sequence = decoded['device_sequence'];
      return sequence is num ? sequence.toInt() : null;
    }
  } on FormatException {
    // Legacy non-JSON payloads carry no sequence.
  }
  return null;
}
