import 'dart:convert';

/// Public verification key for server-signed device licences, injected at
/// build time. The matching private key never leaves the server gateway.
///
/// Accepts a 65-byte uncompressed P-256 point (`0x04 || x || y`) encoded as
/// hex or base64/base64url. Empty in demo/unprovisioned builds, where no
/// licence verification is configured.
const licencePublicKeySetting = String.fromEnvironment(
  'MBOS_LICENCE_PUBLIC_KEY',
);

/// Parses [licencePublicKeySetting]; null when no key is configured.
List<int>? configuredLicencePublicKey() {
  final setting = licencePublicKeySetting.trim();
  if (setting.isEmpty) return null;
  final List<int> bytes;
  if (setting.length == 130 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(setting)) {
    bytes = [
      for (var i = 0; i < setting.length; i += 2)
        int.parse(setting.substring(i, i + 2), radix: 16),
    ];
  } else {
    bytes = base64Url.decode(setting);
  }
  if (bytes.length != 65 || bytes.first != 0x04) {
    throw const FormatException('licence public key must be a P-256 point');
  }
  return bytes;
}
