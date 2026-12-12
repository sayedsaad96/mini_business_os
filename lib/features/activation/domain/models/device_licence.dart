import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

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
    required this.writerId,
    required this.writerEpoch,
    required this.subscriptionStatus,
    required this.validUntil,
    required this.offlineGraceUntil,
    required this.issuedAt,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;
  final String writerId;
  final int writerEpoch;

  /// `active` while the subscription is in force; anything else (suspended,
  /// cancelled) refuses new postings as soon as the device learns of it.
  final String subscriptionStatus;

  /// End of the paid subscription period.
  final DateTime validUntil;

  /// New postings are allowed offline until this moment; afterwards the
  /// device keeps read/export/backup and outbox delivery only.
  final DateTime offlineGraceUntil;
  final DateTime issuedAt;

  static const _clockSkewAllowance = Duration(minutes: 5);

  /// Whether new financial postings may proceed at [now]. A device clock set
  /// before the licence was issued (rollback) is treated as untrusted.
  bool isUsableAt(DateTime now) {
    final moment = now.toUtc();
    if (subscriptionStatus != 'active') return false;
    if (writerEpoch <= 0) return false;
    if (moment.isBefore(issuedAt.toUtc().subtract(_clockSkewAllowance))) {
      return false;
    }
    return !moment.isAfter(offlineGraceUntil.toUtc());
  }

  /// Parses the payload without checking the signature. Callers that act on
  /// the licence must use [DeviceLicenceVerifier.verify] instead.
  static DeviceLicence parse(String token) {
    final parts = token.split('.');
    if (parts.length != 2) {
      throw const FormatException('licence token is malformed');
    }
    final payload = jsonDecode(
      utf8.decode(_decodeSegment(parts[0])),
    ) as Map<String, dynamic>;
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
      return DateTime.parse(value);
    }

    final epoch = payload['writer_epoch'];
    return DeviceLicence(
      merchantId: requireText('merchant_id'),
      branchId: requireText('branch_id'),
      deviceId: requireText('device_id'),
      writerId: requireText('writer_id'),
      writerEpoch: epoch is num ? epoch.toInt() : 0,
      subscriptionStatus: requireText('subscription_status'),
      validUntil: requireDate('valid_until'),
      offlineGraceUntil: requireDate('offline_grace_until'),
      issuedAt: requireDate('issued_at'),
    );
  }

  static Uint8List _decodeSegment(String segment) =>
      Uint8List.fromList(base64Url.decode(segment));
}

/// Verifies licence signatures against the build-configured P-256 public key.
class DeviceLicenceVerifier {
  DeviceLicenceVerifier(List<int> publicKeyPoint)
    : _signer = ECDSASigner(SHA256Digest()) {
    if (publicKeyPoint.length != 65 || publicKeyPoint.first != 0x04) {
      throw const FormatException('licence public key must be a P-256 point');
    }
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
    _signer.init(
      false,
      PublicKeyParameter<ECPublicKey>(ECPublicKey(point, parameters)),
    );
  }

  final ECDSASigner _signer;

  /// Verifies [token] and returns its payload. Throws [FormatException] on
  /// any malformation or signature mismatch.
  DeviceLicence verify(String token) {
    final parts = token.split('.');
    if (parts.length != 2) {
      throw const FormatException('licence token is malformed');
    }
    final payloadBytes = DeviceLicence._decodeSegment(parts[0]);
    final signatureBytes = DeviceLicence._decodeSegment(parts[1]);
    if (signatureBytes.length != 64) {
      throw const FormatException('licence signature is malformed');
    }
    BigInt word(int offset) {
      var value = BigInt.zero;
      for (final byte in signatureBytes.sublist(offset, offset + 32)) {
        value = (value << 8) | BigInt.from(byte);
      }
      return value;
    }

    final valid = _signer.verifySignature(
      payloadBytes,
      ECSignature(word(0), word(32)),
    );
    if (!valid) {
      throw const FormatException('licence signature is invalid');
    }
    return DeviceLicence.parse(token);
  }
}
