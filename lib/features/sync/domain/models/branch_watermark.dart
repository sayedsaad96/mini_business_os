import 'package:equatable/equatable.dart';

/// Server-authoritative watermark for a branch and device, used to verify and
/// reconcile a cloud-linked branch after restoring a local backup before any
/// new operational posting is allowed.
class BranchWatermark extends Equatable {
  const BranchWatermark({
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
    required this.writerEpoch,
    required this.writerEpochStatus,
    required this.deviceStatus,
    required this.serverLastSequence,
    required this.branchLastSequence,
    required this.policyVersion,
    required this.serverTime,
    this.deviceRole = 'writer',
    this.writerId,
    this.serverLastSyncAt,
    this.branchLastEventId,
    this.branchLastReceivedAt,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;
  final String deviceRole;
  final String deviceStatus;
  final String? writerId;
  final int writerEpoch;
  final String writerEpochStatus;
  final int serverLastSequence;
  final DateTime? serverLastSyncAt;
  final int branchLastSequence;
  final String? branchLastEventId;
  final DateTime? branchLastReceivedAt;
  final int policyVersion;
  final DateTime serverTime;

  bool get isActiveWriter =>
      deviceRole != 'owner' &&
      deviceStatus == 'active' &&
      writerEpochStatus == 'active' &&
      writerEpoch > 0;

  Map<String, dynamic> toJson() => {
        'merchant_id': merchantId,
        'branch_id': branchId,
        'device_id': deviceId,
        'device_role': deviceRole,
        'device_status': deviceStatus,
        'writer_id': writerId,
        'writer_epoch': writerEpoch,
        'writer_epoch_status': writerEpochStatus,
        'server_last_sequence': serverLastSequence,
        'server_last_sync_at': serverLastSyncAt?.toUtc().toIso8601String(),
        'branch_last_sequence': branchLastSequence,
        'branch_last_event_id': branchLastEventId,
        'branch_last_received_at':
            branchLastReceivedAt?.toUtc().toIso8601String(),
        'policy_version': policyVersion,
        'server_time': serverTime.toUtc().toIso8601String(),
      };

  factory BranchWatermark.fromJson(Map<String, dynamic> json) {
    DateTime? parseOpt(String key) {
      final raw = json[key];
      return raw is String && raw.isNotEmpty
          ? DateTime.parse(raw).toUtc()
          : null;
    }

    return BranchWatermark(
      merchantId: json['merchant_id'] as String,
      branchId: json['branch_id'] as String,
      deviceId: json['device_id'] as String,
      deviceRole: (json['device_role'] ?? 'writer') as String,
      deviceStatus: (json['device_status'] ?? 'active') as String,
      writerId: json['writer_id'] as String?,
      writerEpoch: (json['writer_epoch'] as num?)?.toInt() ?? 0,
      writerEpochStatus: (json['writer_epoch_status'] ?? 'missing') as String,
      serverLastSequence: (json['server_last_sequence'] as num?)?.toInt() ?? 0,
      serverLastSyncAt: parseOpt('server_last_sync_at'),
      branchLastSequence: (json['branch_last_sequence'] as num?)?.toInt() ?? 0,
      branchLastEventId: json['branch_last_event_id'] as String?,
      branchLastReceivedAt: parseOpt('branch_last_received_at'),
      policyVersion: (json['policy_version'] as num?)?.toInt() ?? 1,
      serverTime: DateTime.parse(json['server_time'] as String).toUtc(),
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
        serverLastSequence,
        serverLastSyncAt,
        branchLastSequence,
        branchLastEventId,
        branchLastReceivedAt,
        policyVersion,
        serverTime,
      ];
}
