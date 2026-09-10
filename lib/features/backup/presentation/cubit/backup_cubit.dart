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
      emit(state.copyWith(status: BackupStatus.loading));
      final manifests = await _backupRepository.getLocalBackupsHistory(merchantId);
      
      DateTime? latestDate;
      if (manifests.isNotEmpty) {
        latestDate = manifests.first.createdAt;
      }

      emit(state.copyWith(
        status: BackupStatus.idle,
        backupsHistory: manifests,
        lastBackupDate: latestDate,
        errorMessage: null,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'فشل تحميل سجل النسخ الاحتياطية: $e',
      ));
    }
  }

  Future<String?> createBackup({
    required String merchantId,
    String? branchId,
  }) async {
    try {
      emit(state.copyWith(
        status: BackupStatus.creating,
        errorMessage: null,
        successMessage: null,
      ));

      final package = await _backupRepository.createBackupPackage(
        merchantId: merchantId,
        branchId: branchId,
      );

      final filePath = await _backupRepository.saveBackupToFile(package);

      final manifests = await _backupRepository.getLocalBackupsHistory(merchantId);
      final latestDate = manifests.isNotEmpty ? manifests.first.createdAt : DateTime.now();

      emit(state.copyWith(
        status: BackupStatus.success,
        successMessage: 'تم إنشاء النسخة الاحتياطية بنجاح وحفظها في التخزين المحلي',
        lastSavedFilePath: filePath,
        backupsHistory: manifests,
        lastBackupDate: latestDate,
      ));

      return filePath;
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'فشل إنشاء النسخة الاحتياطية: $e',
      ));
      return null;
    }
  }

  Future<void> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
  }) async {
    try {
      emit(state.copyWith(
        status: BackupStatus.inspecting,
        errorMessage: null,
      ));

      final validation = await _backupRepository.inspectBackupPayload(
        jsonContent,
        currentMerchantId: currentMerchantId,
      );

      if (!validation.isValid || validation.package == null) {
        emit(state.copyWith(
          status: BackupStatus.error,
          errorMessage: validation.errorMessage ?? 'ملف النسخة الاحتياطية غير صالح',
          activeValidation: validation,
        ));
        return;
      }

      emit(state.copyWith(
        status: BackupStatus.inspected,
        activePackage: validation.package,
        activeValidation: validation,
        errorMessage: null,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'الملف غير صالح أو تالف: $e',
      ));
    }
  }

  Future<void> inspectBackupFile(
    File file, {
    required String currentMerchantId,
  }) async {
    try {
      final content = await file.readAsString();
      await inspectBackupPayload(content, currentMerchantId: currentMerchantId);
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'فشل قراءة ملف النسخة الاحتياطية: $e',
      ));
    }
  }

  Future<void> inspectSavedBackup(
    BackupManifest manifest, {
    required String currentMerchantId,
  }) async {
    try {
      emit(state.copyWith(status: BackupStatus.inspecting));
      final content = await _backupRepository.readBackupFileContent(manifest);
      if (content == null) {
        emit(state.copyWith(
          status: BackupStatus.error,
          errorMessage: 'لم يتم العثور على ملف النسخة الاحتياطية على القرص',
        ));
        return;
      }
      await inspectBackupPayload(content, currentMerchantId: currentMerchantId);
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'فشل قراءة النسخة الاحتياطية: $e',
      ));
    }
  }

  Future<bool> restoreFromActivePackage({
    required String merchantId,
    bool forceOverride = false,
  }) async {
    final package = state.activePackage;
    final validation = state.activeValidation;

    if (package == null || validation == null) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'لا توجد حزمة نسخة احتياطية محددة للاستعادة',
      ));
      return false;
    }

    if (!validation.canRestore && !forceOverride) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'لا يمكن الاستعادة: ${validation.errorMessage ?? "فشل التحقق من صحة الملف"}',
      ));
      return false;
    }

    try {
      emit(state.copyWith(
        status: BackupStatus.restoring,
        errorMessage: null,
      ));

      // 1. Create automatic safety snapshot of current state
      final safetyPath = await _backupRepository.createSafetySnapshot(merchantId);

      // 2. Perform atomic database restore
      await _backupRepository.restoreFromPackage(
        package,
        forceMerchantOverride: forceOverride,
      );

      // 3. Reload backups history
      final manifests = await _backupRepository.getLocalBackupsHistory(merchantId);
      final latestDate = manifests.isNotEmpty ? manifests.first.createdAt : null;

      emit(state.copyWith(
        status: BackupStatus.success,
        successMessage: 'تمت استعادة كافة البيانات بنجاح وأمان',
        safetySnapshotPath: safetyPath,
        backupsHistory: manifests,
        lastBackupDate: latestDate,
        clearActive: true,
      ));

      return true;
    } catch (e) {
      emit(state.copyWith(
        status: BackupStatus.error,
        errorMessage: 'فشل استعادة البيانات: $e',
      ));
      return false;
    }
  }

  void clearInspected() {
    emit(state.copyWith(
      status: BackupStatus.idle,
      clearActive: true,
      errorMessage: null,
    ));
  }

  void resetStatus() {
    emit(state.copyWith(
      status: BackupStatus.idle,
      errorMessage: null,
      successMessage: null,
    ));
  }
}
