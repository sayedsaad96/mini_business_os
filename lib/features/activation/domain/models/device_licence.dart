import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'device_role.dart';

/// A server-signed offline licence for one activated device.
///
/// Token format: `<base64url(payloadJson)>.<base64url(raw signature)>`.
/// The payload segment bytes are exactly what the gateway signed, so
/// verification never depends on re-serializing JSON.
class DeviceLicence {
  const DeviceLicence({
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
    required this.role,
    required this.writerId,
    required this.writerEpoch,
    required this.subscriptionStatus,
    this.rawSubscriptionStatus,
    this.valueFeatures = const {},
    required this.validUntil,
    required this.offlineGraceUntil,
    required this.issuedAt,
    this.keyId,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;

  /// `owner` for the merchant owner device; `writer` for a branch till.
  final DeviceRole role;

  /// Server writer identity for [DeviceRole.writer]; always null for owners.
  final String? writerId;
  final int writerEpoch;

  /// Identifier of the signing key embedded by the gateway so a build holding
  /// a public-key ring can verify licences across key rotation.
  final String? keyId;

  /// `active` while the subscription is in force; anything else (suspended,
  /// cancelled) refuses new postings as soon as the device learns of it.
  final String subscriptionStatus;
  final String? rawSubscriptionStatus;
  final Set<String> valueFeatures;

  /// End of the paid subscription period.
  final DateTime validUntil;

  /// New postings are allowed offline until this moment; afterwards the
  /// device keeps read/export/backup and outbox delivery only.
  final DateTime offlineGraceUntil;
  final DateTime issuedAt;

  static const _clockSkewAllowance = Duration(minutes: 5);

  bool get isWriter => role == DeviceRole.writer;

  /// Whether new financial postings may proceed at [now] for a writer device.
  /// A device clock set before the licence was issued (rollback) is treated
  /// as untrusted. Owner devices are never operational writers.
  bool isUsableAt(DateTime now) {
    final moment = now.toUtc();
    if (!isWriter) return false;
    final writer = writerId;
    if (writer == null || writer.trim().isEmpty) return false;
    if (writerEpoch <= 0) return false;
    if (subscriptionStatus != 'active') return false;
    if (moment.isBefore(issuedAt.toUtc().subtract(_clockSkewAllowance))) {
      return false;
    }
    return moment.isBefore(offlineGraceUntil.toUtc());
  }

  /// Parses the payload without checking the signature. Callers that act on
  /// the licence must use [DeviceLicenceVerifier.verify] instead.
  static DeviceLicence parse(String token) {
    final payload = decodePayload(token);
    String requireText(String key) {
      final value = payload[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('licence is missing $key');
      }
      return value;
    }

    DateTime requireDate(String key) {
      final value = payload[key];
      if (value is! String) {
        throw FormatException('licence is missing $key');
      }
      try {
        return DateTime.parse(value);
      } on FormatException {
        throw FormatException('licence field $key is not a valid date');
      }
    }

    final role = DeviceRole.parse(payload['role'] ?? payload['device_role']);
    final rawEpoch = payload['writer_epoch'];
    if (rawEpoch != null && rawEpoch is! num) {
      throw const FormatException('licence writer_epoch is invalid');
    }
    final epoch = rawEpoch is num ? rawEpoch.toInt() : 0;
    final rawWriterId = payload['writer_id'];
    final String? writerId;
    if (role == DeviceRole.owner) {
      if (rawWriterId != null) {
        throw const FormatException('owner licence must not carry writer_id');
      }
      if (epoch != 0) {
        throw const FormatException('owner licence must carry writer_epoch 0');
      }
      writerId = null;
    } else {
      if (rawWriterId is! String || rawWriterId.trim().isEmpty) {
        throw const FormatException('licence is missing writer_id');
      }
      if (epoch <= 0) {
        throw const FormatException('writer licence requires a positive epoch');
      }
      writerId = rawWriterId;
    }
    final rawKeyId = payload['key_id'];
    final keyId = rawKeyId is String && rawKeyId.trim().isNotEmpty
        ? rawKeyId.trim()
        : null;

    return DeviceLicence(
      merchantId: requireText('merchant_id'),
      branchId: requireText('branch_id'),
      deviceId: requireText('device_id'),
      role: role,
      writerId: writerId,
      writerEpoch: epoch,
      keyId: keyId,
      subscriptionStatus: requireText('subscription_status'),
      rawSubscriptionStatus: payload['raw_subscription_status'] as String?,
      valueFeatures: Set.unmodifiable(
        (payload['value_features'] is List ? payload['value_features'] as List : const [])
            .whereType<String>(),
      ),
      validUntil: requireDate('valid_until'),
      offlineGraceUntil: requireDate('offline_grace_until'),
      issuedAt: requireDate('issued_at'),
    );
  }

  /// Decodes the JSON payload map without verifying its signature.
  static Map<String, dynamic> decodePayload(String token) {
    final parts = token.split('.');
    if (parts.length != 2) {
      throw const FormatException('licence token is malformed');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(_decodeSegment(parts[0])));
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('licence payload is malformed');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('licence payload is malformed');
    }
    return decoded;
  }

  static Uint8List _decodeSegment(String segment) {
    // The gateway uses unpadded base64url. Keep accepting padded licences too.
    if (!RegExp(r'^[A-Za-z0-9_-]+={0,2}$').hasMatch(segment)) {
      throw const FormatException('licence segment is malformed');
    }
    return base64Url.decode(base64Url.normalize(segment));
  }
}

/// Verifies licence signatures against build-configured P-256 public keys.
///
/// A single-key verifier keeps the legacy constructor for one baked key
/// (`key_id` defaults to `k1`). A keyring verifier holds every public point
/// shipped with the build and selects the matching key from the token's
/// `key_id`, so signing keys can rotate without stranding installed builds.
/// Owner and writer bindings are part of the signed payload.
class DeviceLicenceVerifier {
  DeviceLicenceVerifier(List<int> publicKeyPoint)
    : this._({'k1': publicKeyPoint}, defaultKeyId: 'k1');

  DeviceLicenceVerifier.keyring(
    Map<String, List<int>> publicKeyPoints, {
    String? defaultKeyId,
  }) : this._(
         publicKeyPoints,
         defaultKeyId:
             defaultKeyId ??
             (publicKeyPoints.length == 1 ? publicKeyPoints.keys.single : null),
       );

  DeviceLicenceVerifier._(
    Map<String, List<int>> publicKeyPoints, {
    String? defaultKeyId,
  }) : _defaultKeyId = defaultKeyId?.trim() {
    if (publicKeyPoints.isEmpty) {
      throw const FormatException('licence keyring is empty');
    }
    publicKeyPoints.forEach((id, point) {
      if (id.trim().isEmpty) {
        throw const FormatException('licence key id is empty');
      }
      _signers[id] = _signerFor(point);
    });
    if (_defaultKeyId != null && !_signers.containsKey(_defaultKeyId)) {
      throw const FormatException('licence default key id is not in the ring');
    }
  }

  final Map<String, ECDSASigner> _signers = {};
  final String? _defaultKeyId;

  static ECDSASigner _signerFor(List<int> publicKeyPoint) {
    if (publicKeyPoint.length != 65 || publicKeyPoint.first != 0x04) {
      throw const FormatException('licence public key must be a P-256 point');
    }
    final signer = ECDSASigner(SHA256Digest());
    final parameters = ECDomainParameters('secp256r1');
    BigInt coordinate(int offset) {
      final bytes = publicKeyPoint.sublist(offset, offset + 32);
      var value = BigInt.zero;
      for (final byte in bytes) {
        value = (value << 8) | BigInt.from(byte);
      }
      return value;
    }

    final point = parameters.curve.createPoint(coordinate(1), coordinate(33));
    signer.init(
      false,
      PublicKeyParameter<ECPublicKey>(ECPublicKey(point, parameters)),
    );
    return signer;
  }

  /// Verifies [token] and returns its payload. Throws [FormatException] on
  /// any malformation, unknown/missing key id, or signature mismatch.
  DeviceLicence verify(String token) {
    final parts = token.split('.');
    if (parts.length != 2) {
      throw const FormatException('licence token is malformed');
    }
    final Uint8List payloadBytes;
    final Uint8List signatureBytes;
    try {
      payloadBytes = DeviceLicence._decodeSegment(parts[0]);
      signatureBytes = DeviceLicence._decodeSegment(parts[1]);
    } on FormatException {
      throw const FormatException('licence token is malformed');
    }
    if (signatureBytes.length != 64) {
      throw const FormatException('licence signature is malformed');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(payloadBytes));
    } catch (_) {
      throw const FormatException('licence payload is malformed');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('licence payload is malformed');
    }
    final rawKeyId = decoded['key_id'];
    String? keyId;
    if (rawKeyId is String && rawKeyId.trim().isNotEmpty) {
      keyId = rawKeyId.trim();
    } else if (rawKeyId == null) {
      keyId = _defaultKeyId;
    } else {
      throw const FormatException('licence key_id is malformed');
    }
    if (keyId == null) {
      throw const FormatException('licence key_id is missing');
    }
    final signer = _signers[keyId];
    if (signer == null) {
      throw FormatException('licence key_id "$keyId" is not configured');
    }
    BigInt word(int offset) {
      var value = BigInt.zero;
      for (final byte in signatureBytes.sublist(offset, offset + 32)) {
        value = (value << 8) | BigInt.from(byte);
      }
      return value;
    }

    bool valid;
    try {
      valid = signer.verifySignature(
        payloadBytes,
        ECSignature(word(0), word(32)),
      );
    } catch (_) {
      valid = false;
    }
    if (!valid) {
      throw const FormatException('licence signature is invalid');
    }
    return DeviceLicence.parse(token);
  }
}
