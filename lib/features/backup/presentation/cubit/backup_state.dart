import 'package:equatable/equatable.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';
import '../../domain/models/backup_validation_result.dart';

enum BackupStatus {
  idle,
  loading,
  creating,
  inspecting,
  inspected,
  restoring,
  success,
  error,
}

class BackupState extends Equatable {
  final BackupStatus status;
  final String? errorMessage;
  final String? successMessage;
  final BackupPackage? activePackage;
  final BackupValidationResult? activeValidation;
  final List<BackupManifest> backupsHistory;
  final DateTime? lastBackupDate;
  final String? safetySnapshotPath;
  final String? lastSavedFilePath;
  final bool restoreReconciliationPending;

  const BackupState({
    required this.status,
    this.errorMessage,
    this.successMessage,
    this.activePackage,
    this.activeValidation,
    this.backupsHistory = const [],
    this.lastBackupDate,
    this.safetySnapshotPath,
    this.lastSavedFilePath,
    this.restoreReconciliationPending = false,
  });

  factory BackupState.initial() {
    return const BackupState(
      status: BackupStatus.idle,
      backupsHistory: [],
    );
  }

  BackupState copyWith({
    BackupStatus? status,
    String? errorMessage,
    String? successMessage,
    BackupPackage? activePackage,
    BackupValidationResult? activeValidation,
    List<BackupManifest>? backupsHistory,
    DateTime? lastBackupDate,
    String? safetySnapshotPath,
    String? lastSavedFilePath,
    bool? restoreReconciliationPending,
    bool clearActive = false,
  }) {
    return BackupState(
      status: status ?? this.status,
      errorMessage: errorMessage,
      successMessage: successMessage,
      activePackage: clearActive ? null : (activePackage ?? this.activePackage),
      activeValidation: clearActive ? null : (activeValidation ?? this.activeValidation),
      backupsHistory: backupsHistory ?? this.backupsHistory,
      lastBackupDate: lastBackupDate ?? this.lastBackupDate,
      safetySnapshotPath: safetySnapshotPath ?? this.safetySnapshotPath,
      lastSavedFilePath: lastSavedFilePath ?? this.lastSavedFilePath,
      restoreReconciliationPending:
          restoreReconciliationPending ?? this.restoreReconciliationPending,
    );
  }

  @override
  List<Object?> get props => [
        status,
        errorMessage,
        successMessage,
        activePackage,
        activeValidation,
        backupsHistory,
        lastBackupDate,
        safetySnapshotPath,
        lastSavedFilePath,
        restoreReconciliationPending,
      ];
}
