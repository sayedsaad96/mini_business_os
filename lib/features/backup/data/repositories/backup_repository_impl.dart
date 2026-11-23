import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../../core/config/activation_mode.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_package.dart';
import '../../domain/models/backup_validation_result.dart';
import '../../domain/repositories/backup_repository.dart';
import '../services/backup_deserializer.dart';
import '../services/backup_serializer.dart';

class BackupRepositoryImpl implements BackupRepository {
  final BackupSerializer _serializer;
  final BackupDeserializer _deserializer;

  BackupRepositoryImpl(
    this._serializer,
    this._deserializer,
  );

  Future<Directory> _getBackupsDirectory([String? customDirectory]) async {
    if (customDirectory != null) {
      final dir = Directory(customDirectory);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    final supportDir = await getApplicationSupportDirectory();
    final backupsDir = Directory(p.join(supportDir.path, buildActivationMode.backupsDirectory));
    if (!await backupsDir.exists()) {
      await backupsDir.create(recursive: true);
    }
    return backupsDir;
  }

  @override
  Future<BackupPackage> createBackupPackage({
    required String merchantId,
    String? branchId,
  }) async {
    return _serializer.serialize(
      merchantId: merchantId,
      branchId: branchId,
    );
  }

  @override
  Future<String> saveBackupToFile(
    BackupPackage package, {
    String? customDirectory,
  }) async {
    final dir = await _getBackupsDirectory(customDirectory);
    final dateStr =
        DateFormat('yyyy_MM_dd_HHmmss').format(package.manifest.createdAt);
    final filename = 'backup_${package.manifest.merchantId}_$dateStr.mbos';
    final file = File(p.join(dir.path, filename));

    await file.writeAsString(package.serialize(), flush: true);
    return file.path;
  }

  @override
  Future<BackupValidationResult> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
  }) async {
    try {
      final Map<String, dynamic> parsed = jsonDecode(jsonContent);
      if (!parsed.containsKey('manifest') || !parsed.containsKey('data')) {
        return BackupValidationResult.failure(
            'الملف المحدد ليس ملف نسخة احتياطية صالح لنظام Mini Business OS.');
      }

      final package = BackupPackage.fromJson(parsed);
      final isMerchantMatch = package.manifest.merchantId == currentMerchantId;
      final isSchemaSupported = package.manifest.schemaVersion <= BackupManifest.currentSchemaVersion;

      final warnings = <String>[];
      if (!isMerchantMatch) {
        warnings.add(
            'تنبيه: النسخة الاحتياطية تتبع نشاطاً تجارياً آخر (${package.manifest.merchantName}). استعادتها ستستبدل بيانات النشاط الحالي.');
      }

      return BackupValidationResult.success(
        package: package,
        isMerchantMatch: isMerchantMatch,
        isSchemaSupported: isSchemaSupported,
        warnings: warnings,
      );
    } catch (e) {
      return BackupValidationResult.failure(
          'تعذر قراءة أو فحص ملف النسخة الاحتياطية: ${e.toString()}');
    }
  }

  @override
  Future<String> createSafetySnapshot(String merchantId) async {
    final package = await createBackupPackage(merchantId: merchantId);
    final dir = await _getBackupsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, 'safety_backup_pre_restore_$timestamp.mbos'));

    await file.writeAsString(package.serialize(), flush: true);
    return file.path;
  }

  @override
  Future<void> restoreFromPackage(
    BackupPackage package, {
    bool forceMerchantOverride = false,
  }) async {
    await _deserializer.restore(
      package,
      forceMerchantOverride: forceMerchantOverride,
    );
  }

  @override
  Future<List<BackupManifest>> getLocalBackupsHistory(String merchantId) async {
    try {
      final dir = await _getBackupsDirectory();
      final files = await dir.list().toList();
      final manifests = <BackupManifest>[];

      for (final file in files) {
        if (file is File && file.path.endsWith('.mbos')) {
          try {
            final content = await file.readAsString();
            final json = jsonDecode(content) as Map<String, dynamic>;
            if (json.containsKey('manifest')) {
              final manifest = BackupManifest.fromJson(
                  json['manifest'] as Map<String, dynamic>);
              if (manifest.merchantId == merchantId) {
                manifests.add(manifest);
              }
            }
          } catch (_) {
            // ignore corrupted or unreadable files in history list
          }
        }
      }

      manifests.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return manifests;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<String?> readBackupFileContent(BackupManifest manifest) async {
    try {
      final dir = await _getBackupsDirectory();
      final files = await dir.list().toList();
      for (final file in files) {
        if (file is File && file.path.endsWith('.mbos')) {
          final content = await file.readAsString();
          final json = jsonDecode(content) as Map<String, dynamic>;
          if (json.containsKey('manifest')) {
            final m = BackupManifest.fromJson(
                json['manifest'] as Map<String, dynamic>);
            if (m.checksum == manifest.checksum &&
                m.merchantId == manifest.merchantId) {
              return content;
            }
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
