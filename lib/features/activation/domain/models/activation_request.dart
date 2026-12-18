import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';

/// Server-validated categories of activation code.
///
/// The prefix of the issued code selects its purpose; the client derives the
/// kind locally and the gateway rejects a mismatched `expected_kind` before
/// consuming an attempt of another code type.
enum ActivationCodeKind {
  operational('operational'),
  ownerPairing('owner_pairing'),
  replacement('replacement');

  const ActivationCodeKind(this.wireValue);

  final String wireValue;

  static ActivationCodeKind forCode(String code) {
    final normalized = code.trim().toUpperCase();
    if (normalized.startsWith('OWN-')) return ownerPairing;
    if (normalized.startsWith('REP-')) return replacement;
    return operational;
  }
}

/// Redemption request sent to the production activation service.
///
/// The raw code is only ever transmitted to the server; it must never be
/// written to the local database or audit log.
class ActivationRequest extends Equatable {
  ActivationRequest({
    required this.code,
    required this.deviceName,
    required this.deviceFingerprint,
    required this.platform,
    ActivationCodeKind? kind,
    String? idempotencyKey,
  }) : kind = kind ?? ActivationCodeKind.forCode(code),
       idempotencyKey =
           (idempotencyKey == null || idempotencyKey.trim().isEmpty)
           ? deriveIdempotencyKey(
               code: code,
               deviceFingerprint: deviceFingerprint,
             )
           : idempotencyKey.trim();

  final String code;
  final String deviceName;

  /// Stable per-install identifier so the server can return the original
  /// registration when the same device retries after a timeout or crash.
  final String deviceFingerprint;

  final String platform;

  /// Derived from the code prefix unless a caller pins it explicitly.
  final ActivationCodeKind kind;

  /// Device-bound idempotency key; identical for every retry of the same
  /// device + code so a lost response can fetch the original registration
  /// without storing the raw code anywhere.
  final String idempotencyKey;

  static String deriveIdempotencyKey({
    required String code,
    required String deviceFingerprint,
  }) {
    final normalizedCode = code.trim().toUpperCase();
    final fingerprint = deviceFingerprint.trim();
    final digest = sha256.convert(
      utf8.encode(
        'mbos.activation.idempotency.v1\n$fingerprint\n$normalizedCode',
      ),
    );
    return digest.toString();
  }

  Map<String, dynamic> toJson() => {
    'code': code,
    'device_name': deviceName,
    'device_fingerprint': deviceFingerprint,
    'platform': platform,
    'kind': kind.wireValue,
    'idempotency_key': idempotencyKey,
  };

  @override
  List<Object?> get props => [
    code,
    deviceName,
    deviceFingerprint,
    platform,
    kind,
    idempotencyKey,
  ];
}
