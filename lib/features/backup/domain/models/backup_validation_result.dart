import 'package:equatable/equatable.dart';

import '../../../../core/l10n/app_locale_state.dart';

import 'backup_manifest.dart';
import 'backup_package.dart';

class BackupValidationResult extends Equatable {
  final bool isValid;
  final bool isChecksumValid;
  final bool isMerchantMatch;
  final bool isSchemaSupported;
  final bool isBranchMatch;
  final bool isRestoreSupported;
  final BackupManifest? manifest;
  final BackupPackage? package;
  final String? errorMessage;
  final List<String> warnings;

  const BackupValidationResult({
    required this.isValid,
    required this.isChecksumValid,
    required this.isMerchantMatch,
    required this.isSchemaSupported,
    this.isBranchMatch = true,
    this.isRestoreSupported = true,
    this.manifest,
    this.package,
    this.errorMessage,
    this.warnings = const [],
  });

  bool get canRestore =>
      isValid &&
      isChecksumValid &&
      isSchemaSupported &&
      isMerchantMatch &&
      isBranchMatch &&
      isRestoreSupported;

  factory BackupValidationResult.failure(String message) {
    return BackupValidationResult(
      isValid: false,
      isChecksumValid: false,
      isMerchantMatch: false,
      isSchemaSupported: false,
      errorMessage: message,
    );
  }

  factory BackupValidationResult.success({
    required BackupPackage package,
    required bool isMerchantMatch,
    required bool isSchemaSupported,
    bool isBranchMatch = true,
    bool isRestoreSupported = true,
    List<String> warnings = const [],
  }) {
    final isChecksumValid = package.verifyChecksum();

    return BackupValidationResult(
      isValid: isChecksumValid,
      isChecksumValid: isChecksumValid,
      isMerchantMatch: isMerchantMatch,
      isSchemaSupported: isSchemaSupported,
      isBranchMatch: isBranchMatch,
      isRestoreSupported: isRestoreSupported,
      manifest: package.manifest,
      package: package,
      errorMessage: isChecksumValid
          ? null
          : l10n(
              'فشل التحقق من سلامة البيانات: البصمة الرقمية غير متطابقة، ربما تضرر الملف أو تم تعديله.',
              'Data integrity check failed: checksum mismatch. The file may be corrupted or modified.',
            ),
      warnings: warnings,
    );
  }

  @override
  List<Object?> get props => [
    isValid,
    isChecksumValid,
    isMerchantMatch,
    isSchemaSupported,
    isBranchMatch,
    isRestoreSupported,
    manifest,
    package,
    errorMessage,
    warnings,
  ];
}
