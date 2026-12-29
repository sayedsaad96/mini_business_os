import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/repositories/backup_repository.dart';
import '../../../sync/domain/models/operator_control_models.dart';
import '../../../sync/domain/services/operator_control_service.dart';
import 'backup_state.dart';

class BackupCubit extends Cubit<BackupState> {
  final BackupRepository _backupRepository;

  /// Receives the export milestone; absent in tests that never sync.
  final OperatorControlService? _telemetry;

  BackupCubit(this._backupRepository, {this._telemetry})
    : super(BackupState.initial());

  Future<void> loadBackupsHistory(String merchantId) async {
    try {
      _emitWhenOpen(state.copyWith(status: BackupStatus.loading));
      final manifests = await _backupRepository.getLocalBackupsHistory(
        merchantId,
      );
      final reconciliationPending = await _backupRepository
          .isRestoreReconciliationPending();

      DateTime? latestDate;
      if (manifests.isNotEmpty) {
        latestDate = manifests.first.createdAt;
      }

      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.idle,
          backupsHistory: manifests,
          lastBackupDate: latestDate,
          restoreReconciliationPending: reconciliationPending,
          errorMessage: null,
        ),
      );
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'فشل تحميل سجل النسخ الاحتياطية: $e',
            'Failed to load backup history: $e',
          ),
        ),
      );
    }
  }

  Future<String?> createBackup({
    required String merchantId,
    required String passphrase,
    String? branchId,
  }) async {
    try {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.creating,
          errorMessage: null,
          successMessage: null,
        ),
      );

      final package = await _backupRepository.createBackupPackage(
        merchantId: merchantId,
        branchId: branchId,
      );

      final filePath = await _backupRepository.saveBackupToFile(
        package,
        passphrase: passphrase,
      );

      final manifests = await _backupRepository.getLocalBackupsHistory(
        merchantId,
      );
      final latestDate = manifests.isNotEmpty
          ? manifests.first.createdAt
          : DateTime.now();

      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.success,
          successMessage: l10n(
            'تم إنشاء النسخة الاحتياطية بنجاح وحفظها في التخزين المحلي',
            'Backup created and saved to local storage successfully',
          ),
          lastSavedFilePath: filePath,
          backupsHistory: manifests,
          lastBackupDate: latestDate,
        ),
      );

      _telemetry?.track(TelemetryEventNames.backupExported);
      return filePath;
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'فشل إنشاء النسخة الاحتياطية: $e',
            'Failed to create backup: $e',
          ),
        ),
      );
      return null;
    }
  }

  Future<void> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  }) async {
    try {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.inspecting,
          errorMessage: null,
          clearActive: true,
        ),
      );

      final validation = await _backupRepository.inspectBackupPayload(
        jsonContent,
        currentMerchantId: currentMerchantId,
        currentBranchId: currentBranchId,
        passphrase: passphrase,
      );

      if (!validation.isValid || validation.package == null) {
        _emitWhenOpen(
          state.copyWith(
            status: BackupStatus.error,
            errorMessage: validation.errorMessage ??
                l10n(
                  'ملف النسخة الاحتياطية غير صالح',
                  'Invalid backup file',
                ),
            activeValidation: validation,
          ),
        );
        return;
      }

      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.inspected,
          activePackage: validation.package,
          activeValidation: validation,
          errorMessage: null,
        ),
      );
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'الملف غير صالح أو تالف: $e',
            'File is invalid or corrupted: $e',
          ),
        ),
      );
    }
  }

  Future<void> inspectBackupFile(
    File file, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  }) async {
    try {
      _emitWhenOpen(
        state.copyWith(status: BackupStatus.inspecting, clearActive: true),
      );
      if (await file.length() > BackupRepository.maxFileBytes) {
        throw FormatException(
          l10n(
            'حجم ملف النسخة الاحتياطية أكبر من الحد المسموح',
            'Backup file size exceeds the allowed limit',
          ),
        );
      }
      final content = await file.readAsString();
      await inspectBackupPayload(
        content,
        currentMerchantId: currentMerchantId,
        currentBranchId: currentBranchId,
        passphrase: passphrase,
      );
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          clearActive: true,
          errorMessage: l10n(
            'فشل قراءة ملف النسخة الاحتياطية: $e',
            'Failed to read backup file: $e',
          ),
        ),
      );
    }
  }

  Future<void> inspectSavedBackup(
    BackupManifest manifest, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  }) async {
    try {
      _emitWhenOpen(
        state.copyWith(status: BackupStatus.inspecting, clearActive: true),
      );
      final content = await _backupRepository.readBackupFileContent(manifest);
      if (content == null) {
        _emitWhenOpen(
          state.copyWith(
            status: BackupStatus.error,
            errorMessage: l10n(
              'لم يتم العثور على ملف النسخة الاحتياطية على القرص',
              'Backup file not found on disk',
            ),
          ),
        );
        return;
      }
      await inspectBackupPayload(
        content,
        currentMerchantId: currentMerchantId,
        currentBranchId: currentBranchId,
        passphrase: passphrase,
      );
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'فشل قراءة النسخة الاحتياطية: $e',
            'Failed to read backup: $e',
          ),
        ),
      );
    }
  }

  Future<bool> restoreFromActivePackage({
    required String merchantId,
    required String passphrase,
  }) async {
    final package = state.activePackage;
    final validation = state.activeValidation;

    if (package == null || validation == null) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'لا توجد حزمة نسخة احتياطية محددة للاستعادة',
            'No backup package selected for restore',
          ),
        ),
      );
      return false;
    }

    if (!validation.canRestore || !validation.isMerchantMatch) {
      final reason = validation.errorMessage ??
          l10n('فشل التحقق من صحة الملف', 'File validation failed');
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'لا يمكن الاستعادة: $reason',
            'Cannot restore: $reason',
          ),
        ),
      );
      return false;
    }

    try {
      _emitWhenOpen(
        state.copyWith(status: BackupStatus.restoring, errorMessage: null),
      );

      // 1. Create automatic safety snapshot of current state
      final safetyPath = await _backupRepository.createSafetySnapshot(
        merchantId,
        passphrase: passphrase,
      );

      // 2. Perform atomic database restore
      await _backupRepository.restoreFromPackage(package);

      // 3. Reload backups history and read-only reconciliation flag
      final manifests = await _backupRepository.getLocalBackupsHistory(
        merchantId,
      );
      final reconciliationPending = await _backupRepository
          .isRestoreReconciliationPending();
      final latestDate = manifests.isNotEmpty
          ? manifests.first.createdAt
          : null;

      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.success,
          successMessage: reconciliationPending
              ? l10n(
                  'تمت استعادة البيانات في وضع القراءة فقط حتى إتمام المصالحة السحابية.',
                  'Data restored in read-only mode until cloud reconciliation completes.',
                )
              : l10n(
                  'تمت استعادة كافة البيانات بنجاح وأمان',
                  'All data restored safely and successfully',
                ),
          safetySnapshotPath: safetyPath,
          backupsHistory: manifests,
          lastBackupDate: latestDate,
          restoreReconciliationPending: reconciliationPending,
          clearActive: true,
        ),
      );

      return true;
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: l10n(
            'فشل استعادة البيانات: $e',
            'Failed to restore data: $e',
          ),
        ),
      );
      return false;
    }
  }

  void clearInspected() {
    _emitWhenOpen(
      state.copyWith(
        status: BackupStatus.idle,
        clearActive: true,
        errorMessage: null,
      ),
    );
  }

  void resetStatus() {
    _emitWhenOpen(
      state.copyWith(
        status: BackupStatus.idle,
        errorMessage: null,
        successMessage: null,
      ),
    );
  }

  void _emitWhenOpen(BackupState next) {
    if (!isClosed) emit(next);
  }
}
