import 'dart:io';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../domain/models/activation_payload.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/repositories/activation_repository.dart';

class ActivationRepositoryImpl implements ActivationRepository {
  final AppDatabase _db;
  final Uuid _uuid;

  ActivationRepositoryImpl(this._db, [Uuid? uuid]) : _uuid = uuid ?? const Uuid();

  @override
  Future<bool> isDeviceActivated() async {
    final activeDevices = await (_db.select(_db.devices)..where((d) => d.isActive.equals(true))).get();
    return activeDevices.isNotEmpty;
  }

  @override
  Future<Device?> getActiveDevice() async {
    final devices = await (_db.select(_db.devices)..where((d) => d.isActive.equals(true))).get();
    return devices.isNotEmpty ? devices.first : null;
  }

  @override
  Future<Merchant?> getActiveMerchant() async {
    final device = await getActiveDevice();
    if (device == null) return null;
    return (_db.select(_db.merchants)..where((m) => m.id.equals(device.merchantId))).getSingleOrNull();
  }

  @override
  Future<Branch?> getActiveBranch() async {
    final device = await getActiveDevice();
    final branchId = device?.branchId;
    if (device == null || branchId == null) return null;
    return (_db.select(_db.branches)..where((b) => b.id.equals(branchId) &
        b.merchantId.equals(device.merchantId) & b.status.equals('active'))).getSingleOrNull();
  }

  @override
  Future<void> activateDevice({
    required String activationCode,
    required String deviceName,
    BusinessPreset? customPreset,
  }) async {
    final payload = ActivationPayload.parse(activationCode, fallbackPreset: customPreset);
    if (payload.isExpired) {
      throw StateError('رمز التفعيل منتهي الصلاحية');
    }

    final platformName = _resolvePlatform();
    final merchantId = _uuid.v4();
    final branchId = _uuid.v4();
    final deviceId = _uuid.v4();
    final ownerUserId = _uuid.v4();
    final now = DateTime.now();

    // Atomic transaction: all or nothing
    await _db.transaction(() async {
      // 1. Insert Merchant
      await _db.into(_db.merchants).insert(
            MerchantsCompanion.insert(
              id: merchantId,
              merchantCode: payload.merchantCode,
              businessName: payload.businessName,
              businessPreset: payload.preset.code,
              currency: const Value('EGP'),
              createdAt: Value(now),
              syncStatus: const Value('synced'),
            ),
          );

      // 2. Insert Branch
      await _db.into(_db.branches).insert(
            BranchesCompanion.insert(
              id: branchId,
              merchantId: merchantId,
              branchCode: payload.branchCode,
              name: payload.branchName,
              status: const Value('active'),
              createdAt: Value(now),
            ),
          );

      // 3. Insert Operational Device
      await _db.into(_db.devices).insert(
            DevicesCompanion.insert(
              id: deviceId,
              merchantId: merchantId,
              branchId: Value(branchId),
              deviceName: deviceName,
              platform: platformName,
              isActive: const Value(true),
              activatedAt: Value(now),
            ),
          );

      // 4. Insert Initial Owner User Profile
      await _db.into(_db.users).insert(
            UsersCompanion.insert(
              id: ownerUserId,
              merchantId: merchantId,
              name: 'المالك الأساسي',
              role: 'owner',
              pinHash: '0000', // Default PIN can be updated in Settings
              isActive: const Value(true),
              createdAt: Value(now),
            ),
          );

      // 5. Insert Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(ownerUserId),
              action: 'device_activated',
              entityType: 'device',
              entityId: deviceId,
              detailsJson: Value('{"code":"${payload.rawCode}","preset":"${payload.preset.code}"}'),
              createdAt: Value(now),
            ),
          );
    });
  }

  String _resolvePlatform() {
    try {
      if (Platform.isWindows) return 'windows';
      if (Platform.isAndroid) return 'android';
      if (Platform.isIOS) return 'ios';
      if (Platform.isMacOS) return 'macos';
      if (Platform.isLinux) return 'linux';
      return 'unknown';
    } catch (_) {
      return 'unknown';
    }
  }
}
