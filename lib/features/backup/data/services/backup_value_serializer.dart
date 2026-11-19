import 'package:drift/drift.dart';

class BackupValueSerializer extends ValueSerializer {
  const BackupValueSerializer();

  static const _defaults = ValueSerializer.defaults();

  @override
  dynamic toJson<T>(T value) =>
      value is BigInt ? value.toString() : _defaults.toJson(value);

  @override
  T fromJson<T>(dynamic json) {
    if ((json is String || json is int) && BigInt.zero is T) {
      final value = BigInt.parse(json.toString());
      final limit = BigInt.one << 63;
      if (value < -limit || value >= limit) {
        throw FormatException('Backup integer exceeds the signed 64-bit range');
      }
      return value as T;
    }
    return _defaults.fromJson<T>(json);
  }
}
