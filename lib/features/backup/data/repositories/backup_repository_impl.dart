import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/config/activation_mode.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';
import '../../domain/models/backup_validation_result.dart';
import '../../domain/repositories/backup_repository.dart';
import '../services/backup_deserializer.dart';
import '../services/backup_file_codec.dart';
import '../services/backup_local_access.dart';
import '../services/backup_package_validation.dart';
import '../services/backup_serializer.dart';

class BackupRepositoryImpl implements BackupRepository {
  final BackupSerializer _serializer;
  final BackupDeserializer _deserializer;
  final AppDatabase? _db;
  final Directory? _backupDirectory;
  final Future<T> Function<T>(Future<T> Function() action)?
  _runWithSyncSuspended;
  final _authenticated = Expando<bool>();
  static const _codec = BackupFileCodec();

  BackupRepositoryImpl(
    this._serializer,
    this._deserializer, {
    this._db,
    this._backupDirectory,
    this._runWithSyncSuspended,
  });

  Future<Directory> _getBackupsDirectory([String? customDirectory]) async {
    final directory =
        customDirectory ??
        _backupDirectory?.path ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          buildActivationMode.backupsDirectory,
        );
    return Directory(directory).create(recursive: true);
  }

  @override
  Future<BackupPackage> createBackupPackage({
    required String merchantId,
    String? branchId,
  }) => _serializer.serialize(merchantId: merchantId, branchId: branchId);

  @override
  Future<String> saveBackupToFile(
    BackupPackage package, {
    required String passphrase,
    String? customDirectory,
  }) async {
    validateCurrentBackup(package);
    final sealed = await _codec.seal(package, passphrase);
    final directory = await _getBackupsDirectory(customDirectory);
    final staging = await directory.createTemp('.backup-');
    final temporary = File(p.join(staging.path, 'encrypted.tmp'));
    try {
      await temporary.writeAsString(sealed.content, flush: true);
      final path = p.join(directory.path, 'backup_${sealed.id}.mbos');
      if (await File(path).exists()) {
        throw StateError(
          l10n(
            'تعذّر حجز اسم جديد للنسخة الاحتياطية.',
            'Could not reserve a new backup file name.',
          ),
        );
      }
      return (await temporary.rename(path)).path;
    } finally {
      if (await temporary.exists()) await temporary.delete();
      await staging.delete();
    }
  }

  @override
  Future<BackupValidationResult> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  }) async {
    try {
      final json = _parse(jsonContent);
      final encrypted = json['format'] == BackupFileCodec.format;
      if (encrypted && (passphrase == null || passphrase.isEmpty)) {
        return BackupValidationResult.failure(
          l10n(
            'أدخل عبارة استرداد النسخة المشفّرة.',
            'Enter the encrypted backup passphrase.',
          ),
        );
      }
      final package = encrypted
          ? await _codec.open(json, passphrase!)
          : BackupPackage.fromJson(json);
      final manifest = package.manifest;
      final isCurrent = manifest.hasRestorableSchema;
      final schemaSupported =
          manifest.format == 'mbos_backup' &&
          manifest.version == 1 &&
          manifest.schemaVersion >= 1 &&
          manifest.schemaVersion <= BackupManifest.currentSchemaVersion;
      if (encrypted && isCurrent) validateCurrentBackup(package);

      final sourceDevices = package.data['devices'] ?? const [];
      final activeDevices = sourceDevices.where(
        (row) => row['isActive'] == true,
      );
      final deviceBranch = activeDevices.singleOrNull?['branchId'];
      final branchMatch =
          currentBranchId == null ||
          ((manifest.branchId == null ||
                  manifest.branchId == currentBranchId) &&
              (deviceBranch == null || deviceBranch == currentBranchId));
      final merchantMatch = manifest.merchantId == currentMerchantId;
      final db = _db;
      final accessDiffers =
          db != null &&
          encrypted &&
          merchantMatch &&
          isCurrent &&
          await hasLocalAccessDifferences(db, package);
      final result = BackupValidationResult.success(
        package: package,
        isMerchantMatch: merchantMatch,
        isSchemaSupported: schemaSupported,
        isBranchMatch: branchMatch,
        isRestoreSupported: encrypted && isCurrent,
        warnings: [
          if (!merchantMatch)
            l10n(
              'النسخة تتبع نشاطًا تجاريًا مختلفًا.',
              'This backup belongs to a different business.',
            ),
          if (!branchMatch)
            l10n(
              'النسخة تتبع فرعًا مختلفًا.',
              'This backup belongs to a different branch.',
            ),
          if (!encrypted || !isCurrent)
            l10n(
              'هذه الصيغة متاحة للمعاينة. الاستعادة تتطلب نسخة مشفّرة بالصيغة الحالية.',
              'This format is preview-only. Restoring requires an encrypted backup in the current format.',
            ),
          if (accessDiffers)
            l10n(
              'تختلف صلاحيات الموظفين أو قيود الفروع المحلية عن هذه النسخة. سيتم الاحتفاظ بالقيود المحلية الحالية عند الاستعادة.',
              'Local staff permissions or branch restrictions differ from this snapshot. Current local access restrictions will be preserved on restore.',
            ),
        ],
      );
      if (result.canRestore) _authenticated[package] = true;
      return result;
    } catch (_) {
      return BackupValidationResult.failure(
        l10n(
          'تعذّر فتح النسخة. تحقّق من عبارة الاسترداد وسلامة الملف.',
          'Could not open the backup. Check the passphrase and file integrity.',
        ),
      );
    }
  }

  @override
  Future<String> createSafetySnapshot(
    String merchantId, {
    required String passphrase,
  }) async {
    final package = await createBackupPackage(merchantId: merchantId);
    return saveBackupToFile(package, passphrase: passphrase);
  }

  @override
  Future<void> restoreFromPackage(
    BackupPackage package, {
    bool? requireCloudReconciliation,
  }) async {
    if (_authenticated[package] != true) {
      throw StateError(
        l10n(
          'يجب فحص نسخة مشفّرة مطابقة قبل الاستعادة.',
          'A matching encrypted backup must be inspected before restoring.',
        ),
      );
    }
    Future<void> performRestore() => _deserializer.restore(
      package,
      requireCloudReconciliation: requireCloudReconciliation,
    );
    final suspend = _runWithSyncSuspended;
    if (suspend != null) {
      await suspend(performRestore);
    } else {
      await performRestore();
    }
    _authenticated[package] = null;
  }

  @override
  Future<bool> isRestoreReconciliationPending() async {
    final db = _db;
    if (db == null) return false;
    final row = await (db.select(db.syncMeta)
          ..where(
            (tbl) => tbl.key.equals(
              BackupDeserializer.restoreReconciliationRequiredKey,
            ),
          ))
        .getSingleOrNull();
    return row?.value == 'true';
  }

  @override
  Stream<bool> watchRestoreReconciliationPending() {
    final db = _db;
    if (db == null) return Stream<bool>.value(false);
    return (db.select(db.syncMeta)
          ..where(
            (tbl) => tbl.key.equals(
              BackupDeserializer.restoreReconciliationRequiredKey,
            ),
          ))
        .watchSingleOrNull()
        .map((row) => row?.value == 'true');
  }

  Stream<File> _backupFiles() async* {
    final directory = await _getBackupsDirectory();
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is File && p.extension(entry.path) == '.mbos') yield entry;
    }
  }

  Map<String, dynamic> _parse(String content) {
    if (content.length > BackupRepository.maxFileBytes) {
      throw FormatException(
        l10n(
          'حجم ملف النسخة يتجاوز الحد المدعوم.',
          'Backup file size exceeds the supported limit.',
        ),
      );
    }
    return jsonDecode(content) as Map<String, dynamic>;
  }

  Future<String> _readFile(File file) async {
    if (await file.length() > BackupRepository.maxFileBytes) {
      throw FormatException(
        l10n(
          'حجم ملف النسخة يتجاوز الحد المدعوم.',
          'Backup file size exceeds the supported limit.',
        ),
      );
    }
    return file.readAsString();
  }

  BackupManifest _historyManifest(String content) {
    final json = _parse(content);
    if (json['format'] == BackupFileCodec.format) {
      return _codec.readHeader(json);
    }
    return BackupManifest.fromJson(json['manifest'] as Map<String, dynamic>);
  }

  @override
  Future<List<BackupManifest>> getLocalBackupsHistory(String merchantId) async {
    final manifests = <BackupManifest>[];
    await for (final file in _backupFiles()) {
      try {
        final manifest = _historyManifest(await _readFile(file));
        if (manifest.merchantId == merchantId) manifests.add(manifest);
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    return manifests..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<String?> readBackupFileContent(BackupManifest manifest) async {
    await for (final file in _backupFiles()) {
      try {
        final content = await _readFile(file);
        final saved = _historyManifest(content);
        if (saved.merchantId != manifest.merchantId) continue;
        final id = manifest.storageId;
        if (id != null
            ? id == saved.storageId
            : saved.storageId == null && saved.checksum == manifest.checksum) {
          return content;
        }
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }
}
