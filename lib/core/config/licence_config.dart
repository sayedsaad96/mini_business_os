import 'dart:convert';

/// Public verification keys for server-signed device licences, injected at
/// build time. The matching private keys never leave the server gateway.
///
/// Accepts 65-byte uncompressed P-256 points (`0x04 || x || y`) encoded as hex
/// or base64/base64url. Empty in demo/unprovisioned builds, where no licence
/// verification is configured.
const licencePublicKeySetting = String.fromEnvironment(
  'MBOS_LICENCE_PUBLIC_KEY',
);

/// JSON object mapping key ids to public points, e.g.
/// `{"k1":"04...","k2":"04..."}`. Lets builds verify licences signed with any
/// key in the ring while the gateway rotates its active signing key.
const licencePublicKeyringSetting = String.fromEnvironment(
  'MBOS_LICENCE_PUBLIC_KEYRING',
);

/// Default key id for legacy tokens that predate the `key_id` claim.
const licencePublicKeyIdSetting = String.fromEnvironment(
  'MBOS_LICENCE_PUBLIC_KEY_ID',
);

List<int> _decodePublicPoint(String setting, String label) {
  final value = setting.trim();
  if (value.isEmpty) {
    throw FormatException('$label is empty');
  }
  final List<int> bytes;
  if (value.length == 130 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(value)) {
    bytes = [
      for (var i = 0; i < value.length; i += 2)
        int.parse(value.substring(i, i + 2), radix: 16),
    ];
  } else {
    try {
      // Accept standard and URL-safe base64, padded or unpadded.
      final urlSafe = value.replaceAll('+', '-').replaceAll('/', '_');
      bytes = base64Decode(base64Url.normalize(urlSafe));
    } on FormatException {
      throw FormatException('$label is not a valid public key encoding');
    }
  }
  if (bytes.length != 65 || bytes.first != 0x04) {
    throw FormatException('$label must be a 65-byte uncompressed P-256 point');
  }
  return bytes;
}

/// Parses the legacy single [licencePublicKeySetting]; null when unset.
List<int>? configuredLicencePublicKey() {
  final setting = licencePublicKeySetting.trim();
  if (setting.isEmpty) return null;
  return _decodePublicPoint(setting, 'licence public key');
}

/// Parses the full verification keyring: either the JSON map from
/// [licencePublicKeyringSetting] or the single legacy key (id
/// [licencePublicKeyIdSetting] or `k1`). Returns an empty map when no key is
/// configured.
Map<String, List<int>> configuredLicencePublicKeys() {
  final ringSetting = licencePublicKeyringSetting.trim();
  if (ringSetting.isNotEmpty) {
    final Object? decoded;
    try {
      decoded = jsonDecode(ringSetting);
    } on FormatException {
      throw const FormatException('licence public keyring is not valid JSON');
    }
    if (decoded is! Map<String, dynamic> || decoded.isEmpty) {
      throw const FormatException('licence public keyring must be a JSON map');
    }
    final keys = <String, List<int>>{};
    decoded.forEach((id, value) {
      final keyId = id.trim();
      if (keyId.isEmpty || value is! String) {
        throw const FormatException('licence public keyring entry is invalid');
      }
      keys[keyId] = _decodePublicPoint(value, 'licence public key "$keyId"');
    });
    final preferred = licencePublicKeyIdSetting.trim();
    if (preferred.isNotEmpty && !keys.containsKey(preferred)) {
      throw const FormatException(
        'licence public key id is not present in the keyring',
      );
    }
    return keys;
  }
  final single = configuredLicencePublicKey();
  if (single == null) return const {};
  final id = licencePublicKeyIdSetting.trim();
  return {id.isEmpty ? 'k1' : id: single};
}

/// Default key id for tokens without an embedded `key_id`, or null when the
/// keyring cannot choose a single default.
String? configuredLicenceDefaultKeyId() {
  final keys = configuredLicencePublicKeys();
  if (keys.isEmpty) return null;
  final preferred = licencePublicKeyIdSetting.trim();
  if (preferred.isNotEmpty) return preferred;
  if (keys.length == 1) return keys.keys.single;
  return null;
}
