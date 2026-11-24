import '../models/backup_manifest.dart';
import '../models/backup_package.dart';
import '../models/backup_validation_result.dart';

abstract class BackupRepository {
  static const maxFileBytes = 64 * 1024 * 1024 + 4096;

  /// Generates a complete backup package from local database tables
  Future<BackupPackage> createBackupPackage({
    required String merchantId,
    String? branchId,
  });

  /// Writes the backup package to disk as a `.mbos` file
  Future<String> saveBackupToFile(
    BackupPackage package, {
    required String passphrase,
    String? customDirectory,
  });

  /// Reads and inspects a backup JSON payload without altering the database
  Future<BackupValidationResult> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  });

  /// Creates an automatic safety snapshot of current database state before restoration
  Future<String> createSafetySnapshot(
    String merchantId, {
    required String passphrase,
  });

  /// Atomically restores all database tables from a valid backup package
  Future<void> restoreFromPackage(BackupPackage package);

  /// Returns a list of local backup manifests stored on this device
  Future<List<BackupManifest>> getLocalBackupsHistory(String merchantId);

  /// Reads the full JSON string content of a stored backup corresponding to a manifest
  Future<String?> readBackupFileContent(BackupManifest manifest);
}
