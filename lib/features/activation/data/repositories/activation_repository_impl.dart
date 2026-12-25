import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/activation_mode.dart';
import '../../../../core/database/app_database.dart';
import '../../../auth/data/repositories/staff_repository_impl.dart';
import '../../../auth/data/services/staff_pin_credentials.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../domain/models/activation_payload.dart';
import '../../domain/models/activation_registration.dart';
import '../../domain/models/activation_request.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/models/device_licence.dart';
import '../../domain/models/device_role.dart';
import '../../domain/repositories/activation_repository.dart';
import '../../domain/services/activation_client.dart';
import '../../domain/services/device_licence_store.dart';

/// Optional two-step contract for server-provisioned activation and `OWN-`
/// owner pairing: Step 1 authorizes the code with the server without any PIN,
/// and Step 2 creates the local owner PIN on the device.
abstract class TwoStepActivationRepository {
  Future<ActivationRegistration> authorizeCode({
    required String activationCode,
    required String deviceName,
  });

  Future<void> completeLocalEnrollment({
    required ActivationRegistration registration,
    required String deviceName,
    required String ownerPin,
  });
}

class ActivationRepositoryImpl
    implements ActivationRepository, TwoStepActivationRepository {
  final AppDatabase _db;
  final Uuid _uuid;
  final StaffPinCredentials? _credentials;
  final ActivationMode mode;

  /// Wired only when the build is provisioned with a server. Its presence
  /// routes redemption through the production activation service instead of
  /// the built-in demo profiles.
  final ActivationClient? _client;

  /// Supplies a stable per-install fingerprint so server retries of the same
  /// device return the original registration. Defaults to a file persisted in
  /// the application support directory.
  final Future<String> Function()? _deviceFingerprint;

  /// Secure store for the signed licence and device token. Wired in
  /// production; null keeps the legacy entitlement-only behaviour (used by
  /// tests driving fake clients).
  final DeviceLicenceStore? _licenceStore;

  /// Verifies licence signatures when the build carries the gateway public
  /// key. When configured, a server response without a valid licence is
  /// refused outright.
  final DeviceLicenceVerifier? _licenceVerifier;

  ActivationRepositoryImpl(
    this._db, {
    Uuid? uuid,
    this._credentials,
    this._client,
    this._deviceFingerprint,
    this.mode = buildActivationMode,
    this._licenceStore,
    this._licenceVerifier,
  }) : _uuid = uuid ?? const Uuid();

  bool get _allowsDemo => buildActivationMode.allowsDemo && mode.allowsDemo;

  @override
  Future<bool> isDeviceActivated() async {
    return await getActiveDevice() != null;
  }

  @override
  Future<Device?> getActiveDevice() async {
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
    final client = _client;
    if (client != null) {
      if (await getActiveDevice() != null) {
        throw StateError('هذا الجهاز مفعّل بالفعل');
      }
      await _activateFromServer(
        client,
        activationCode: activationCode,
        deviceName: deviceName,
        ownerPin: ownerPin,
      );
      return;
    }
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

  /// Production redemption: the server validates the code once, issues the
  /// authoritative identities, and signs the entitlement. The raw code never
  /// reaches the local database; the audit trail records only the server
  /// registration IDs.
  @override
  Future<ActivationRegistration> authorizeCode({
    required String activationCode,
    required String deviceName,
  }) async {
    final client = _client;
    if (client == null) {
      throw StateError(productionActivationUnavailableMessage);
    }
    if (await getActiveDevice() != null) {
      throw StateError('هذا الجهاز مفعّل بالفعل');
    }
    final fingerprint = await _resolveDeviceFingerprint();
    final registration = await client.redeem(
      ActivationRequest(
        code: activationCode,
        deviceName: deviceName,
        deviceFingerprint: fingerprint,
        platform: _resolvePlatform(),
      ),
    );
    // Verify the signed licence before prompting for the local owner PIN.
    _resolveCredentials(registration);
    return registration;
  }

  @override
  Future<void> completeLocalEnrollment({
    required ActivationRegistration registration,
    required String deviceName,
    required String ownerPin,
  }) async {
    final credentials = _resolveCredentials(registration);
    await _persistRegistration(
      registration,
      deviceName: deviceName,
      ownerPin: ownerPin,
      credentials: credentials,
    );
  }

  Future<void> _activateFromServer(
    ActivationClient client, {
    required String activationCode,
    required String deviceName,
    required String ownerPin,
  }) async {
    final registration = await authorizeCode(
      activationCode: activationCode,
      deviceName: deviceName,
    );
    await completeLocalEnrollment(
      registration: registration,
      deviceName: deviceName,
      ownerPin: ownerPin,
    );
  }

  Future<void> _persistRegistration(
    ActivationRegistration registration, {
    required String deviceName,
    required String ownerPin,
    StoredDeviceCredentials? credentials,
  }) async {
    // Save credentials first so a failed database transaction can clear them
    // cleanly instead of orphaning an activated device.
    if (credentials != null) await _licenceStore?.save(credentials);
    final now = DateTime.now();
    try {
      await _db.transaction(() async {
        if (await getActiveDevice() != null) {
          throw StateError('هذا الجهاز مفعّل بالفعل');
        }
        await _db
            .into(_db.merchants)
            .insert(
              MerchantsCompanion.insert(
                id: registration.merchantId,
                merchantCode: registration.merchantCode,
                businessName: registration.businessName,
                businessPreset: registration.businessPresetCode,
                currency: const Value('EGP'),
                createdAt: Value(now),
                syncStatus: const Value('pending'),
              ),
            );

        await _db
            .into(_db.branches)
            .insert(
              BranchesCompanion.insert(
                id: registration.branchId,
                merchantId: registration.merchantId,
                branchCode: registration.branchCode,
                name: registration.branchName,
                status: const Value('active'),
                createdAt: Value(now),
              ),
            );

        await _db
            .into(_db.devices)
            .insert(
              DevicesCompanion.insert(
                id: registration.deviceId,
                merchantId: registration.merchantId,
                branchId: Value(registration.branchId),
                deviceName: deviceName,
                platform: _resolvePlatform(),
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
              merchantId: registration.merchantId,
              branchId: registration.branchId,
              name: 'المالك الأساسي',
              role: UserRole.owner,
              pin: ownerPin,
            );

        await _db
            .into(_db.auditLogs)
            .insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: registration.merchantId,
                branchId: Value(registration.branchId),
                userId: Value(owner.id),
                action: 'device_activated',
                entityType: 'device',
                entityId: registration.deviceId,
                detailsJson: Value(
                  jsonEncode({
                    'mode': 'production',
                    'role': registration.role.wireValue,
                    'writer_id': registration.writerId,
                    'writer_epoch': registration.writerEpoch,
                    'entitlement_expires_at': registration.entitlementExpiresAt
                        .toIso8601String(),
                  }),
                ),
                createdAt: Value(now),
              ),
            );
      });
    } catch (_) {
      if (credentials != null) await _licenceStore?.clear();
      rethrow;
    }
  }

  /// Verifies the licence carried by [registration] and binds it to the
  /// registered identities. Returns the credentials to persist, or null for
  /// legacy server responses without a licence when no verifier is
  /// configured.
  StoredDeviceCredentials? _resolveCredentials(
    ActivationRegistration registration,
  ) {
    final token = registration.licenceToken;
    final verifier = _licenceVerifier;
    if (token == null || token.isEmpty) {
      if (verifier != null) {
        throw const FormatException('server licence is missing');
      }
      return null;
    }
    if (verifier == null) {
      throw const FormatException('licence verification key is not configured');
    }
    final licence = verifier.verify(token);
    if (licence.merchantId != registration.merchantId ||
        licence.branchId != registration.branchId ||
        licence.deviceId != registration.deviceId ||
        licence.role != registration.role) {
      throw const FormatException('licence does not match the registration');
    }
    if (registration.role == DeviceRole.owner) {
      if (registration.writerId != null ||
          licence.writerId != null ||
          licence.writerEpoch != 0) {
        throw const FormatException('owner licence carries a writer binding');
      }
      if (registration.writerEpoch != null && registration.writerEpoch != 0) {
        throw const FormatException(
          'owner registration writer epoch is invalid',
        );
      }
    } else {
      if (registration.writerId == null ||
          registration.writerId!.trim().isEmpty ||
          licence.writerId != registration.writerId) {
        throw const FormatException(
          'licence does not match the writer identity',
        );
      }
      if (licence.writerEpoch <= 0 ||
          (registration.writerEpoch != null &&
              licence.writerEpoch != registration.writerEpoch)) {
        throw const FormatException('licence writer epoch is invalid');
      }
    }
    return StoredDeviceCredentials(
      licenceToken: token,
      deviceToken: registration.deviceToken,
      production: true,
    );
  }

  Future<String> _resolveDeviceFingerprint() async {
    final provider = _deviceFingerprint;
    if (provider != null) return provider();
    final support = await getApplicationSupportDirectory();
    final file = File(p.join(support.path, 'device_fingerprint.txt'));
    if (file.existsSync()) {
      final existing = file.readAsStringSync().trim();
      if (existing.isNotEmpty) return existing;
    }
    final fingerprint = _uuid.v4();
    await file.writeAsString(fingerprint, flush: true);
    return fingerprint;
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
