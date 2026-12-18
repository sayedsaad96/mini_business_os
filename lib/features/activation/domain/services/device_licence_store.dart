/// Durable store for the signed licence and the device token.
///
/// These are device credentials: they live in secure storage, never in the
/// SQLite database or a portable backup. [cached] is populated by [load]
/// (called once at startup) and kept current by [save], so synchronous
/// callers such as HTTP auth-header providers can read the device token.
abstract interface class DeviceLicenceStore {
  StoredDeviceCredentials? get cached;

  /// True when this installation is pinned to production activation
  /// independently of whether licence data is currently present in secure
  /// storage. Losing or corrupting the credentials blob must move the client
  /// into restricted mode, never back into demo behaviour.
  bool get productionPinned;

  Future<StoredDeviceCredentials?> load();

  Future<void> save(StoredDeviceCredentials credentials);

  Future<void> clear();
}

class StoredDeviceCredentials {
  const StoredDeviceCredentials({
    this.licenceToken,
    this.deviceToken,
    this.production = false,
  });

  /// Signed offline licence token; null until the server issues one.
  final String? licenceToken;

  /// Bearer token for the sync gateway; refreshed with every licence.
  final String? deviceToken;

  /// True when this device was activated against the production server.
  /// Production devices must hold a valid licence to post; demo devices
  /// (no licence) are unaffected.
  final bool production;

  Map<String, dynamic> toJson() => {
    'licence_token': licenceToken,
    'device_token': deviceToken,
    'production': production,
  };

  factory StoredDeviceCredentials.fromJson(Map<String, dynamic> json) =>
      StoredDeviceCredentials(
        licenceToken: json['licence_token'] as String?,
        deviceToken: json['device_token'] as String?,
        production: json['production'] as bool? ?? false,
      );
}
