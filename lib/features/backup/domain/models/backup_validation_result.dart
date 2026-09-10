import 'package:equatable/equatable.dart';
import 'backup_manifest.dart';
import 'backup_package.dart';

class BackupValidationResult extends Equatable {
  final bool isValid;
  final bool isChecksumValid;
  final bool isMerchantMatch;
  final bool isSchemaSupported;
  final BackupManifest? manifest;
  final BackupPackage? package;
  final String? errorMessage;
  final List<String> warnings;

  const BackupValidationResult({
    required this.isValid,
    required this.isChecksumValid,
    required this.isMerchantMatch,
    required this.isSchemaSupported,
    this.manifest,
    this.package,
    this.errorMessage,
    this.warnings = const [],
  });

  bool get canRestore => isValid && isChecksumValid && isSchemaSupported;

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
    List<String> warnings = const [],
  }) {
    final isChecksumValid = package.verifyChecksum();

    return BackupValidationResult(
      isValid: isChecksumValid,
      isChecksumValid: isChecksumValid,
      isMerchantMatch: isMerchantMatch,
      isSchemaSupported: isSchemaSupported,
      manifest: package.manifest,
      package: package,
      errorMessage: isChecksumValid
          ? null
          : 'فشل التحقق من سلامة البيانات: البصمة الرقمية (Checksum) غير متطابقة، ربما تضرر الملف أو تم تعديله.',
      warnings: warnings,
    );
  }

  @override
  List<Object?> get props => [
        isValid,
        isChecksumValid,
        isMerchantMatch,
        isSchemaSupported,
        manifest,
        package,
        errorMessage,
        warnings,
      ];
}
