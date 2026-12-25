import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/backup_manifest.dart';
import '../../domain/repositories/backup_repository.dart';
import 'backup_state.dart';

class BackupCubit extends Cubit<BackupState> {
  final BackupRepository _backupRepository;

  BackupCubit(this._backupRepository) : super(BackupState.initial());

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
          errorMessage: 'فشل تحميل سجل النسخ الاحتياطية: $e',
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
          successMessage:
              'تم إنشاء النسخة الاحتياطية بنجاح وحفظها في التخزين المحلي',
          lastSavedFilePath: filePath,
          backupsHistory: manifests,
          lastBackupDate: latestDate,
        ),
      );

      return filePath;
    } catch (e) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage: 'فشل إنشاء النسخة الاحتياطية: $e',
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
            errorMessage:
                validation.errorMessage ?? 'ملف النسخة الاحتياطية غير صالح',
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
          errorMessage: 'الملف غير صالح أو تالف: $e',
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
        throw const FormatException(
          'حجم ملف النسخة الاحتياطية أكبر من الحد المسموح',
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
          errorMessage: 'فشل قراءة ملف النسخة الاحتياطية: $e',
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
            errorMessage: 'لم يتم العثور على ملف النسخة الاحتياطية على القرص',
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
          errorMessage: 'فشل قراءة النسخة الاحتياطية: $e',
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
          errorMessage: 'لا توجد حزمة نسخة احتياطية محددة للاستعادة',
        ),
      );
      return false;
    }

    if (!validation.canRestore || !validation.isMerchantMatch) {
      _emitWhenOpen(
        state.copyWith(
          status: BackupStatus.error,
          errorMessage:
              'لا يمكن الاستعادة: ${validation.errorMessage ?? "فشل التحقق من صحة الملف"}',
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
              ? 'تمت استعادة البيانات في وضع القراءة فقط حتى إتمام المصالحة السحابية.'
              : 'تمت استعادة كافة البيانات بنجاح وأمان',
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
          errorMessage: 'فشل استعادة البيانات: $e',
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
