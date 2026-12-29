import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';

class BackupFileCodec {
  static const format = 'mbos_encrypted_backup';
  static const _version = 1;
  static const _saltSize = 16;
  static const _nonceSize = 12;
  static const _tagSize = 16;
  static const _maxPayloadBytes = 48 * 1024 * 1024;
  static final _storageId = RegExp(r'^[0-9a-f-]{36}$');

  const BackupFileCodec();

  Future<({String id, String content})> seal(
    BackupPackage package,
    String passphrase,
  ) {
    final id = const Uuid().v4();
    final manifest = package.manifest;
    final merchant = manifest.merchantId;
    final createdAt = manifest.createdAt.toUtc().toIso8601String();
    final isEnglish = AppLocaleState.isEnglish;
    return Isolate.run(() {
      if (passphrase.runes.length < 12 || passphrase.trim().isEmpty) {
        throw FormatException(
          isEnglish
              ? 'Passphrase must be at least 12 characters long.'
              : 'عبارة الاسترداد تحتاج إلى 12 حرفًا على الأقل.',
        );
      }
      final cleartext = Uint8List.fromList(utf8.encode(package.serialize()));
      if (cleartext.length > _maxPayloadBytes) {
        throw FormatException(
          isEnglish
              ? 'Backup size exceeds the supported encryption limit.'
              : 'حجم النسخة يتجاوز الحد المدعوم للتشفير.',
        );
      }
      final random = Random.secure();
      final salt = _randomBytes(random, _saltSize);
      final nonce = _randomBytes(random, _nonceSize);
      final header = _header(id, merchant, createdAt, salt, nonce);
      final password = _passwordBytes(passphrase, isEnglish);
      try {
        final encrypted = _cipher(
          true,
          password,
          salt,
          nonce,
          header,
        ).process(cleartext);
        return (
          id: id,
          content: jsonEncode({
            ...header,
            'ciphertext': base64Encode(encrypted),
          }),
        );
      } finally {
        cleartext.fillRange(0, cleartext.length, 0);
        password.fillRange(0, password.length, 0);
      }
    });
  }

  Future<BackupPackage> open(Map<String, dynamic> json, String passphrase) {
    final manifest = readHeader(json);
    final id = manifest.storageId!;
    final createdAt = json['createdAt'] as String;
    final merchant = manifest.merchantId;
    final isEnglish = AppLocaleState.isEnglish;
    return Isolate.run(() {
      final salt = _readFixedBytes(json['salt'], _saltSize, isEnglish);
      final nonce = _readFixedBytes(json['nonce'], _nonceSize, isEnglish);
      final encoded = json['ciphertext'];
      if (encoded is! String ||
          encoded.length > ((_maxPayloadBytes + _tagSize + 2) ~/ 3) * 4) {
        throw FormatException(
          isEnglish
              ? 'Backup size exceeds the supported limit.'
              : 'حجم النسخة يتجاوز الحد المدعوم.',
        );
      }
      final encrypted = base64Decode(encoded);
      if (encrypted.length <= _tagSize ||
          encrypted.length > _maxPayloadBytes + _tagSize) {
        throw FormatException(
          isEnglish
              ? 'Encrypted backup content is invalid.'
              : 'محتوى النسخة المشفّرة غير صالح.',
        );
      }
      final header = _header(id, merchant, createdAt, salt, nonce);
      final password = _passwordBytes(passphrase, isEnglish);
      Uint8List? cleartext;
      try {
        cleartext = _cipher(
          false,
          password,
          salt,
          nonce,
          header,
        ).process(encrypted);
        final package = BackupPackage.fromJson(
          jsonDecode(utf8.decode(cleartext)) as Map<String, dynamic>,
        );
        if (package.manifest.merchantId != merchant ||
            package.manifest.createdAt.toUtc() != manifest.createdAt) {
          throw FormatException(
            isEnglish
                ? 'Backup metadata does not match.'
                : 'بيانات تعريف النسخة غير متطابقة.',
          );
        }
        return package;
      } finally {
        if (cleartext != null) cleartext.fillRange(0, cleartext.length, 0);
        password.fillRange(0, password.length, 0);
      }
    });
  }

  BackupManifest readHeader(Map<String, dynamic> json) {
    final id = json['storageId'];
    final merchant = json['merchantId'];
    final timestamp = json['createdAt'];
    final date = timestamp is String ? DateTime.tryParse(timestamp) : null;
    if (json['format'] != format ||
        json['version'] != _version ||
        id is! String ||
        !_storageId.hasMatch(id) ||
        merchant is! String ||
        merchant.isEmpty ||
        merchant.length > 256 ||
        date == null ||
        !date.isUtc) {
      throw FormatException(
        l10n(
          'تعريف النسخة المشفرة غير صالح.',
          'Encrypted backup header is invalid.',
        ),
      );
    }
    return BackupManifest(
      storageId: id,
      merchantId: merchant,
      merchantName: '',
      createdAt: date,
      checksum: '',
      entityCounts: const {},
    );
  }

  static Map<String, Object> _header(
    String id,
    String merchant,
    String createdAt,
    Uint8List salt,
    Uint8List nonce,
  ) => {
    'format': format,
    'version': _version,
    'storageId': id,
    'merchantId': merchant,
    'createdAt': createdAt,
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
  };

  // Version 1 fixes the KDF cost. Imported files cannot select the memory cost.
  static GCMBlockCipher _cipher(
    bool encrypt,
    Uint8List password,
    Uint8List salt,
    Uint8List nonce,
    Map<String, Object> header,
  ) {
    final kdf = Argon2BytesGenerator()
      ..init(
        Argon2Parameters(
          Argon2Parameters.ARGON2_id,
          salt,
          version: Argon2Parameters.ARGON2_VERSION_13,
          desiredKeyLength: 32,
          memory: 65536,
          iterations: 3,
          lanes: 4,
        ),
      );
    final key = kdf.process(password);
    try {
      return GCMBlockCipher(AESEngine())..init(
        encrypt,
        AEADParameters(
          KeyParameter(key),
          _tagSize * 8,
          nonce,
          Uint8List.fromList(utf8.encode(jsonEncode(header))),
        ),
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  static Uint8List _passwordBytes(String passphrase, bool isEnglish) {
    if (passphrase.isEmpty || passphrase.length > 1024) {
      throw FormatException(
        isEnglish ? 'Passphrase is invalid.' : 'عبارة الاسترداد غير صالحة.',
      );
    }
    return Uint8List.fromList(utf8.encode(passphrase));
  }

  static Uint8List _randomBytes(Random random, int length) =>
      Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

  static Uint8List _readFixedBytes(Object? value, int length, bool isEnglish) {
    if (value is! String || value.length != ((length + 2) ~/ 3) * 4) {
      throw FormatException(
        isEnglish
            ? 'Encrypted backup header is invalid.'
            : 'تعريف النسخة المشفرة غير صالح.',
      );
    }
    final bytes = base64Decode(value);
    if (bytes.length != length) {
      throw FormatException(
        isEnglish
            ? 'Encrypted backup header is invalid.'
            : 'تعريف النسخة المشفرة غير صالح.',
      );
    }
    return bytes;
  }
}
