import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:mini_business_os/features/activation/domain/models/device_licence.dart';
import 'package:pointycastle/export.dart';

/// Deterministic P-256 keypair used to sign and verify licences in tests.
///
/// Production builds only ever embed the public point; the matching private
/// key never leaves the gateway runtime.
class TestLicenceKey {
  TestLicenceKey({String seed = 'mbos-test-licence-key'}) {
    _parameters = ECDomainParameters('secp256r1');
    final digest = crypto.sha256.convert(utf8.encode(seed)).bytes;
    var value = BigInt.zero;
    for (final byte in digest) {
      value = (value << 8) | BigInt.from(byte);
    }
    _privateValue = value % (_parameters.n - BigInt.one) + BigInt.one;
    final point = _parameters.G * _privateValue;
    publicPoint = [
      0x04,
      ..._word(point!.x!.toBigInteger()!),
      ..._word(point.y!.toBigInteger()!),
    ];
  }

  late final ECDomainParameters _parameters;
  late final BigInt _privateValue;
  late final List<int> publicPoint;

  static List<int> _word(BigInt value) {
    final bytes = <int>[];
    var remaining = value;
    for (var i = 0; i < 32; i++) {
      bytes.insert(0, (remaining & BigInt.from(0xff)).toInt());
      remaining = remaining >> 8;
    }
    return bytes;
  }

  String sign(Map<String, dynamic> payload, {String? keyId}) {
    final claims = keyId == null ? payload : {...payload, 'key_id': keyId};
    final payloadBytes = Uint8List.fromList(utf8.encode(jsonEncode(claims)));
    final signer = ECDSASigner(SHA256Digest());
    signer.init(
      true,
      ParametersWithRandom(
        PrivateKeyParameter<ECPrivateKey>(
          ECPrivateKey(_privateValue, _parameters),
        ),
        SecureRandom('Fortuna')..seed(
          KeyParameter(Uint8List.fromList(List.generate(32, (i) => i + 1))),
        ),
      ),
    );
    final signature = signer.generateSignature(payloadBytes) as ECSignature;
    final raw = [..._word(signature.r), ..._word(signature.s)];
    return '${base64Url.encode(payloadBytes)}.${base64Url.encode(raw)}';
  }

  DeviceLicenceVerifier get verifier => DeviceLicenceVerifier(publicPoint);
}

/// Builds a licence payload shaped like the gateway's signed claims.
Map<String, dynamic> licencePayload({
  String merchantId = 'merchant-1',
  String branchId = 'branch-1',
  String deviceId = 'device-1',
  String role = 'writer',
  String? writerId = 'writer-1',
  int writerEpoch = 3,
  String status = 'active',
  DateTime? validUntil,
  DateTime? graceUntil,
  DateTime? issuedAt,
}) {
  final now = DateTime.now().toUtc();
  final owner = role == 'owner';
  return {
    'merchant_id': merchantId,
    'branch_id': branchId,
    'device_id': deviceId,
    'role': role,
    'writer_id': owner ? null : writerId,
    'writer_epoch': owner ? 0 : writerEpoch,
    'subscription_status': status,
    'valid_until': (validUntil ?? now.add(const Duration(days: 20)))
        .toIso8601String(),
    'offline_grace_until': (graceUntil ?? now.add(const Duration(days: 27)))
        .toIso8601String(),
    'issued_at': (issuedAt ?? now).toIso8601String(),
  };
}
