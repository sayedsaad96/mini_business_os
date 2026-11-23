import 'dart:io';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/activation_mode.dart';
import '../../../../core/database/app_database.dart';
import '../../../auth/data/repositories/staff_repository_impl.dart';
import '../../../auth/data/services/staff_pin_credentials.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../domain/models/activation_payload.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/repositories/activation_repository.dart';

class ActivationRepositoryImpl implements ActivationRepository {
  final AppDatabase _db;
  final Uuid _uuid;
  final StaffPinCredentials? _credentials;
  final ActivationMode mode;

  ActivationRepositoryImpl(
    this._db, {
    Uuid? uuid,
    this._credentials,
    this.mode = buildActivationMode,
  }) : _uuid = uuid ?? const Uuid();

  bool get _allowsDemo => buildActivationMode.allowsDemo && mode.allowsDemo;

  @override
  Future<bool> isDeviceActivated() async {
    return await getActiveDevice() != null;
  }

  @override
  Future<Device?> getActiveDevice() async {
    if (!_allowsDemo) return null;
    final devices =
        await (_db.select(_db.devices)
              ..where((d) => d.isActive.equals(true))
              ..limit(2))
            .get();
    if (devices.length > 1) throw StateError('يوجد أكثر من جهاز نشط');
    return devices.isEmpty ? null : devices.single;
  }

  @override
  Future<Merchant?> getActiveMerchant() async {
    final device = await getActiveDevice();
    if (device == null) return null;
    return (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(device.merchantId))).getSingleOrNull();
  }

  @override
  Future<Branch?> getActiveBranch() async {
    final device = await getActiveDevice();
    final branchId = device?.branchId;
    if (device == null || branchId == null) return null;
    return (_db.select(_db.branches)..where(
          (b) =>
              b.id.equals(branchId) &
              b.merchantId.equals(device.merchantId) &
              b.status.equals('active'),
        ))
        .getSingleOrNull();
  }

  @override
  Future<void> activateDevice({
    required String activationCode,
    required String deviceName,
    BusinessPreset? customPreset,
    required String ownerPin,
  }) async {
    if (!_allowsDemo) {
      throw StateError(productionActivationUnavailableMessage);
    }
    final payload = ActivationPayload.parse(
      activationCode,
      fallbackPreset: customPreset,
    );
    final platformName = _resolvePlatform();
    final merchantId = _uuid.v4();
    final branchId = _uuid.v4();
    final deviceId = _uuid.v4();
    final now = DateTime.now();

    // Atomic transaction: all or nothing
    await _db.transaction(() async {
      if (await getActiveDevice() != null) {
        throw StateError('هذا الجهاز مفعّل بالفعل');
      }
      // 1. Insert Merchant
      await _db
          .into(_db.merchants)
          .insert(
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
      await _db
          .into(_db.branches)
          .insert(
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
      await _db
          .into(_db.devices)
          .insert(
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

      final owner =
          await StaffRepositoryImpl(
            _db,
            uuid: _uuid,
            credentials: _credentials,
          ).createStaffMember(
            merchantId: merchantId,
            branchId: branchId,
            name: 'المالك الأساسي',
            role: UserRole.owner,
            pin: ownerPin,
          );

      // 5. Insert Audit Log
      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(owner.id),
              action: 'device_activated',
              entityType: 'device',
              entityId: deviceId,
              detailsJson: Value(
                '{"mode":"demo","preset":"${payload.preset.code}"}',
              ),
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
