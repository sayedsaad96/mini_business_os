import 'package:equatable/equatable.dart';

import '../../../../core/l10n/app_locale_state.dart';

class BackupManifest extends Equatable {
  // The backup format evolves independently of the local SQLite schema.
  static const currentSchemaVersion = 39;
  bool get hasRestorableSchema =>
      schemaVersion == 37 ||
      schemaVersion == 38 ||
      schemaVersion == currentSchemaVersion;

  final String format;
  final int version;
  final String appVersion;
  final int schemaVersion;
  final String merchantId;
  final String merchantName;
  final String? branchId;
  final String? branchName;
  final DateTime createdAt;
  final String checksum;
  final Map<String, int> entityCounts;
  final String? storageId;
  final String? deviceId;
  final int? writerEpoch;
  final int? lastDeviceSequence;

  const BackupManifest({
    this.format = 'mbos_backup',
    this.version = 1,
    this.appVersion = '1.0.0',
    this.schemaVersion = 1,
    required this.merchantId,
    required this.merchantName,
    this.branchId,
    this.branchName,
    required this.createdAt,
    required this.checksum,
    required this.entityCounts,
    this.storageId,
    this.deviceId,
    this.writerEpoch,
    this.lastDeviceSequence,
  });

  int get totalEntities =>
      entityCounts.values.fold(0, (sum, count) => sum + count);

  Map<String, dynamic> toJson() {
    return {
      'format': format,
      'version': version,
      'appVersion': appVersion,
      'schemaVersion': schemaVersion,
      'merchantId': merchantId,
      'merchantName': merchantName,
      'branchId': branchId,
      'branchName': branchName,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'checksum': checksum,
      'entityCounts': entityCounts,
      if (deviceId != null) 'deviceId': deviceId,
      if (writerEpoch != null) 'writerEpoch': writerEpoch,
      if (lastDeviceSequence != null) 'lastDeviceSequence': lastDeviceSequence,
    };
  }

  factory BackupManifest.fromJson(Map<String, dynamic> json) {
    final countsRaw = json['entityCounts'] as Map<String, dynamic>? ?? {};
    final counts = countsRaw.map((k, v) => MapEntry(k, v as int));

    return BackupManifest(
      format: json['format'] as String? ?? 'mbos_backup',
      version: json['version'] as int? ?? 1,
      appVersion: json['appVersion'] as String? ?? '1.0.0',
      schemaVersion: json['schemaVersion'] as int? ?? 1,
      merchantId: json['merchantId'] as String,
      merchantName: json['merchantName'] as String? ?? l10n('التاجر', 'Merchant'),
      branchId: json['branchId'] as String?,
      branchName: json['branchName'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      checksum: json['checksum'] as String,
      entityCounts: counts,
      deviceId: json['deviceId'] as String?,
      writerEpoch: (json['writerEpoch'] as num?)?.toInt(),
      lastDeviceSequence: (json['lastDeviceSequence'] as num?)?.toInt(),
    );
  }

  @override
  List<Object?> get props => [
    format,
    version,
    appVersion,
    schemaVersion,
    merchantId,
    merchantName,
    branchId,
    branchName,
    createdAt.toUtc(),
    checksum,
    entityCounts,
    storageId,
    deviceId,
    writerEpoch,
    lastDeviceSequence,
  ];
}
