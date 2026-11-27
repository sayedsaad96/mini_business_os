import 'package:equatable/equatable.dart';

/// Redemption request sent to the production activation service.
///
/// The raw code is only ever transmitted to the server; it must never be
/// written to the local database or audit log.
class ActivationRequest extends Equatable {
  const ActivationRequest({
    required this.code,
    required this.deviceName,
    required this.deviceFingerprint,
    required this.platform,
  });

  final String code;
  final String deviceName;

  /// Stable per-install identifier so the server can return the original
  /// registration when the same device retries after a timeout or crash.
  final String deviceFingerprint;

  final String platform;

  Map<String, dynamic> toJson() => {
    'code': code,
    'device_name': deviceName,
    'device_fingerprint': deviceFingerprint,
    'platform': platform,
  };

  @override
  List<Object?> get props => [code, deviceName, deviceFingerprint, platform];
}
