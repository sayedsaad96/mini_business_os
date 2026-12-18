import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../../core/config/activation_mode.dart';
import '../../domain/services/device_licence_store.dart';

/// Keystore-backed credentials for real installs.
///
/// Demo and production installs use separate storage keys (matching the
/// separate databases and PIN stores). Production pinning lives in its own
/// record, independent of the credentials blob, so losing or corrupting the
/// licence data leaves the installation pinned to production restricted mode
/// instead of falling back to demo posting.
class SecureDeviceLicenceStore implements DeviceLicenceStore {
  SecureDeviceLicenceStore({
    FlutterSecureStorage? storage,
    ActivationMode mode = buildActivationMode,
    bool? productionPinned,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _mode = mode,
       _basePinned = productionPinned ?? !mode.allowsDemo;

  static const _credentialsKey = 'mbos_device_credentials_v1';
  static const _productionPinKey = 'mbos_device_production_pin_v1';

  final FlutterSecureStorage _storage;
  final ActivationMode _mode;
  final bool _basePinned;
  StoredDeviceCredentials? _cached;
  bool _storedPinned = false;

  String get _scopedCredentialsKey =>
      _mode.allowsDemo ? 'demo.$_credentialsKey' : _credentialsKey;

  String get _scopedProductionPinKey =>
      _mode.allowsDemo ? 'demo.$_productionPinKey' : _productionPinKey;

  @override
  StoredDeviceCredentials? get cached => _cached;

  @override
  bool get productionPinned =>
      _basePinned || _storedPinned || (_cached?.production ?? false);

  @override
  Future<StoredDeviceCredentials?> load() async {
    final pin = await _storage.read(key: _scopedProductionPinKey);
    if (pin == '1' || pin == 'true') _storedPinned = true;
    if (_cached != null) return _cached;
    final raw = await _storage.read(key: _scopedCredentialsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      _cached = StoredDeviceCredentials.fromJson(decoded);
    } catch (_) {
      // Corrupt or unreadable credentials count as lost data; the separate
      // production pin still keeps the device out of demo behaviour.
      _cached = null;
      return null;
    }
    if (_cached!.production) _storedPinned = true;
    return _cached;
  }

  @override
  Future<void> save(StoredDeviceCredentials credentials) async {
    if (credentials.production) {
      _storedPinned = true;
      await _storage.write(key: _scopedProductionPinKey, value: '1');
    }
    _cached = credentials;
    await _storage.write(
      key: _scopedCredentialsKey,
      value: jsonEncode(credentials.toJson()),
    );
  }

  @override
  Future<void> clear() async {
    // Production pinning is deliberately kept: clearing credentials must not
    // make a production installation look like demo.
    _cached = null;
    await _storage.delete(key: _scopedCredentialsKey);
  }
}

/// Process-local store for tests and widget previews that must not touch
/// the platform keystore.
class InMemoryDeviceLicenceStore implements DeviceLicenceStore {
  factory InMemoryDeviceLicenceStore({bool productionPinned = false}) =>
      InMemoryDeviceLicenceStore._(productionPinned);

  InMemoryDeviceLicenceStore._(this._productionPinned);

  StoredDeviceCredentials? _cached;
  bool _productionPinned;

  @override
  StoredDeviceCredentials? get cached => _cached;

  @override
  bool get productionPinned =>
      _productionPinned || (_cached?.production ?? false);

  @override
  Future<StoredDeviceCredentials?> load() async => _cached;

  @override
  Future<void> save(StoredDeviceCredentials credentials) async {
    _cached = credentials;
    if (credentials.production) _productionPinned = true;
  }

  @override
  Future<void> clear() async {
    _cached = null;
  }
}
