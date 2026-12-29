import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/argon2.dart';

import '../../../../core/config/activation_mode.dart';
import '../../../../core/l10n/app_locale_state.dart';

typedef StaffPinKdf = Future<Uint8List> Function(
  Uint8List password,
  Uint8List salt,
  Uint8List pepper,
  Uint8List identity,
);

class StaffPinCredentials {
  StaffPinCredentials()
    : this.withStorage(
        readSecret: () => const FlutterSecureStorage().read(
          key: buildActivationMode.staffPinStorageKey,
        ),
        writeSecret: (value) => const FlutterSecureStorage().write(
          key: buildActivationMode.staffPinStorageKey,
          value: value,
        ),
      );

  StaffPinCredentials.withStorage({
    required this._readSecret,
    required this._writeSecret,
    StaffPinKdf? kdf,
  }) : _kdf = kdf ?? _derivePinInBackground;

  static const modernPrefix = r'$argon2id$v=19$m=19456,t=2,p=1$';
  static const _saltLength = 16;
  static const _keyLength = 32;
  static final _legacyPattern = RegExp(r'^[a-f0-9]{64}$');

  final Future<String?> Function() _readSecret;
  final Future<void> Function(String) _writeSecret;
  final StaffPinKdf _kdf;

  static bool isModern(String verifier) => _parse(verifier) != null;
  static bool isLegacy(String verifier) =>
      verifier.length == 64 && _legacyPattern.hasMatch(verifier);

  Future<void> requireExistingSecret() async {
    await _installationKey(allowCreation: false);
  }

  Future<String> encode({
    required String pin,
    required String identity,
    required bool allowSecretCreation,
  }) async {
    final pepper = await _installationKey(allowCreation: allowSecretCreation);
    final salt = _secureBytes(_saltLength);
    final tag = await _kdf(
      utf8.encode(pin),
      salt,
      pepper,
      _associatedData(identity),
    );
    return '$modernPrefix${_base64(salt)}\$${_base64(tag)}';
  }

  Future<bool> verify({
    required String pin,
    required String identity,
    required String verifier,
  }) async {
    final stored = _parse(verifier);
    if (stored == null) return false;
    final pepper = await _installationKey(allowCreation: false);
    final tag = await _kdf(
      utf8.encode(pin),
      stored.salt,
      pepper,
      _associatedData(identity),
    );
    return _sameBytes(tag, stored.tag);
  }

  Future<Uint8List> _installationKey({required bool allowCreation}) async {
    final current = await _readSecret();
    if (current != null) {
      return _decode(current, _keyLength) ??
          (throw StateError(
            l10n(
              'مفتاح حماية رموز الموظفين غير صالح.',
              'Staff PIN protection key is invalid.',
            ),
          ));
    }
    if (!allowCreation) {
      throw StateError(
        l10n(
          'مفتاح حماية رموز الموظفين غير متاح على هذا الجهاز.',
          'Staff PIN protection key is unavailable on this device.',
        ),
      );
    }
    final key = _secureBytes(_keyLength);
    final encoded = _base64(key);
    await _writeSecret(encoded);
    final saved = await _readSecret();
    final persisted = saved == null ? null : _decode(saved, _keyLength);
    if (persisted == null || !_sameBytes(key, persisted)) {
      throw StateError(
        l10n(
          'تعذر حفظ مفتاح حماية رموز الموظفين.',
          'Unable to save staff PIN protection key.',
        ),
      );
    }
    return key;
  }

  static ({Uint8List salt, Uint8List tag})? _parse(String verifier) {
    const encodedSaltLength = 22;
    const encodedTagLength = 43;
    final saltEnd = modernPrefix.length + encodedSaltLength;
    if (verifier.length != saltEnd + 1 + encodedTagLength ||
        !verifier.startsWith(modernPrefix) ||
        verifier[saltEnd] != r'$') {
      return null;
    }
    final salt = _decode(
      verifier.substring(modernPrefix.length, saltEnd),
      _saltLength,
    );
    final tag = _decode(verifier.substring(saltEnd + 1), _keyLength);
    return salt == null || tag == null ? null : (salt: salt, tag: tag);
  }

  static String _base64(Uint8List input) =>
      base64UrlEncode(input).replaceAll('=', '');

  static Uint8List? _decode(String encoded, int expectedLength) {
    if (encoded.length != (expectedLength * 8 + 5) ~/ 6) return null;
    try {
      final bytes = base64Url.decode(base64Url.normalize(encoded));
      return bytes.length == expectedLength && _base64(bytes) == encoded
          ? bytes
          : null;
    } on FormatException {
      return null;
    }
  }

  static Uint8List _secureBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List.generate(length, (_) => random.nextInt(256)),
    );
  }

  static Uint8List _associatedData(String identity) =>
      utf8.encode('mini-business-os/staff-pin/v1:$identity');

  static bool _sameBytes(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }
}

Future<Uint8List> _derivePinInBackground(
  Uint8List password,
  Uint8List salt,
  Uint8List pepper,
  Uint8List identity,
) => Isolate.run(() {
  final parameters = Argon2Parameters(
    Argon2Parameters.ARGON2_id,
    salt,
    desiredKeyLength: 32,
    secret: pepper,
    additional: identity,
    memory: 19456,
    iterations: 2,
    lanes: 1,
    version: Argon2Parameters.ARGON2_VERSION_13,
  );
  final generator = Argon2BytesGenerator()..init(parameters);
  return generator.process(password);
});
