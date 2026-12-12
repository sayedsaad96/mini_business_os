import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../domain/services/device_licence_store.dart';

/// Keystore-backed credentials for real installs.
class SecureDeviceLicenceStore implements DeviceLicenceStore {
  SecureDeviceLicenceStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'mbos_device_credentials_v1';

  final FlutterSecureStorage _storage;
  StoredDeviceCredentials? _cached;

  @override
  StoredDeviceCredentials? get cached => _cached;

  @override
  Future<StoredDeviceCredentials?> load() async {
    if (_cached != null) return _cached;
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return null;
    _cached = StoredDeviceCredentials.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    return _cached;
  }

  @override
  Future<void> save(StoredDeviceCredentials credentials) async {
    _cached = credentials;
    await _storage.write(key: _key, value: jsonEncode(credentials.toJson()));
  }

  @override
  Future<void> clear() async {
    _cached = null;
    await _storage.delete(key: _key);
  }
}

/// Process-local store for tests and widget previews that must not touch
/// the platform keystore.
class InMemoryDeviceLicenceStore implements DeviceLicenceStore {
  StoredDeviceCredentials? _cached;

  @override
  StoredDeviceCredentials? get cached => _cached;

  @override
  Future<StoredDeviceCredentials?> load() async => _cached;

  @override
  Future<void> save(StoredDeviceCredentials credentials) async {
    _cached = credentials;
  }

  @override
  Future<void> clear() async {
    _cached = null;
  }
}
