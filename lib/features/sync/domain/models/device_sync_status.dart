import 'package:equatable/equatable.dart';

/// Server-authoritative status of this device and writer epoch, returned by
/// the gateway before any control pull, entitlement refresh or outbox push.
///
/// `server_time` is the trusted reference used to detect a rolled-back device
/// clock. `last_sync_at`/`last_sequence` describe the last bundle the server
/// durably accepted for this device.
class DeviceSyncStatus extends Equatable {
  const DeviceSyncStatus({
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
    required this.deviceRole,
    required this.deviceStatus,
    required this.writerId,
    required this.writerEpoch,
    required this.writerEpochStatus,
    required this.subscriptionStatus,
    required this.validUntil,
    required this.offlineGraceUntil,
    required this.policyVersion,
    required this.serverTime,
    required this.lastSyncAt,
    required this.lastSequence,
    required this.recoveryAllowed,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;
  final String deviceRole;
  final String deviceStatus;
  final String? writerId;
  final int writerEpoch;
  final String writerEpochStatus;
  final String subscriptionStatus;
  final DateTime validUntil;
  final DateTime offlineGraceUntil;
  final int policyVersion;
  final DateTime serverTime;
  final DateTime? lastSyncAt;
  final int lastSequence;
  final bool recoveryAllowed;

  bool get deviceActive => deviceStatus == 'active';

  bool get epochActive =>
      deviceRole == 'owner' || writerEpochStatus == 'active';

  bool get isActiveWriter => deviceActive && epochActive;

  bool get entitlementGraceOpen =>
      subscriptionStatus == 'active' &&
      DateTime.now().toUtc().isBefore(offlineGraceUntil.toUtc());

  Map<String, dynamic> toJson() => {
        'merchant_id': merchantId,
        'branch_id': branchId,
        'device_id': deviceId,
        'device_role': deviceRole,
        'device_status': deviceStatus,
        'writer_id': writerId,
        'writer_epoch': writerEpoch,
        'writer_epoch_status': writerEpochStatus,
        'subscription_status': subscriptionStatus,
        'valid_until': validUntil.toUtc().toIso8601String(),
        'offline_grace_until': offlineGraceUntil.toUtc().toIso8601String(),
        'policy_version': policyVersion,
        'server_time': serverTime.toUtc().toIso8601String(),
        'last_sync_at': lastSyncAt?.toUtc().toIso8601String(),
        'last_sequence': lastSequence,
        'recovery_allowed': recoveryAllowed,
      };

  factory DeviceSyncStatus.fromJson(Map<String, dynamic> json) {
    DateTime parse(String key) =>
        DateTime.parse(json[key] as String).toUtc();
    return DeviceSyncStatus(
      merchantId: json['merchant_id'] as String,
      branchId: json['branch_id'] as String,
      deviceId: json['device_id'] as String,
      deviceRole: (json['device_role'] ?? json['role'] ?? 'writer') as String,
      deviceStatus: (json['device_status'] ?? 'active') as String,
      writerId: json['writer_id'] as String?,
      writerEpoch: (json['writer_epoch'] as num?)?.toInt() ?? 0,
      writerEpochStatus: (json['writer_epoch_status'] ?? 'active') as String,
      subscriptionStatus:
          (json['subscription_status'] ?? 'suspended') as String,
      validUntil: parse('valid_until'),
      offlineGraceUntil: parse('offline_grace_until'),
      policyVersion: (json['policy_version'] as num?)?.toInt() ?? 1,
      serverTime: parse('server_time'),
      lastSyncAt: json['last_sync_at'] == null
          ? null
          : DateTime.parse(json['last_sync_at'] as String).toUtc(),
      lastSequence: (json['last_sequence'] as num?)?.toInt() ?? 0,
      recoveryAllowed: json['recovery_allowed'] == true,
    );
  }

  @override
  List<Object?> get props => [
        merchantId,
        branchId,
        deviceId,
        deviceRole,
        deviceStatus,
        writerId,
        writerEpoch,
        writerEpochStatus,
        subscriptionStatus,
        validUntil,
        offlineGraceUntil,
        policyVersion,
        serverTime,
        lastSyncAt,
        lastSequence,
        recoveryAllowed,
      ];
}
