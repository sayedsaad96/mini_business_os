import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Canonical JSON shared by the local posting writer and the sync client.
///
/// Object keys are sorted at every depth; list order is preserved. The server
/// applies the same canonicalization before accepting a bundle, so the hash is
/// comparable across Dart, TypeScript and Postgres.
///
/// Drift row serialisers expose `BigInt` columns unchanged. JSON has no
/// arbitrary-precision number, so those values are written as decimal strings;
/// the server sees the same string when it verifies the canonical hash.
Object? jsonSafeValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: jsonSafeValue(value[key])};
  }
  if (value is Iterable) {
    return value.map(jsonSafeValue).toList();
  }
  if (value is BigInt) {
    return value.toString();
  }
  if (value is DateTime) {
    return value.toUtc().toIso8601String();
  }
  return value;
}

Object? canonicalJsonValue(Object? value) => jsonSafeValue(value);

String canonicalJson(Object? value) => jsonEncode(canonicalJsonValue(value));

String contentHash(Object? value) =>
    sha256.convert(utf8.encode(canonicalJson(value))).toString();

/// Hash of a posting bundle.
///
/// A top-level `payload_hash` is ignored, exactly like the server's
/// `sync.bundle_hash`, so the same helper can verify a received bundle.
String bundleContentHash(Map<String, Object?> bundle) {
  final unsigned = Map<String, Object?>.from(bundle)..remove('payload_hash');
  return contentHash(unsigned);
}
