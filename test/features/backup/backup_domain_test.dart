import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_validation_result.dart';

void main() {
  group('Backup Domain Models Unit Tests', () {
    final now = DateTime(2026, 9, 10, 16, 30);
    final dummyData = {
      'products': [
        {'id': 'p1', 'name': 'قميص رجالي', 'price': 35000},
        {'id': 'p2', 'name': 'بنطلون جينز', 'price': 45000},
      ],
      'customers': [
        {'id': 'c1', 'name': 'أحمد محمد', 'phone': '01012345678'},
      ],
    };

    final checksum = BackupPackage.computeChecksum(dummyData);

    test('BackupManifest serializes and deserializes accurately', () {
      final manifest = BackupManifest(
        merchantId: 'm-100',
        merchantName: 'محل السعادة',
        branchId: 'b-100',
        branchName: 'الفرع الرئيسي',
        createdAt: now,
        checksum: checksum,
        entityCounts: const {'products': 2, 'customers': 1},
      );

      final json = manifest.toJson();
      final fromJson = BackupManifest.fromJson(json);

      expect(json['createdAt'], now.toUtc().toIso8601String());
      expect(fromJson.createdAt.isUtc, isTrue);
      expect(fromJson.merchantId, equals('m-100'));
      expect(fromJson.merchantName, equals('محل السعادة'));
      expect(fromJson.branchId, equals('b-100'));
      expect(fromJson.totalEntities, equals(3));
      expect(fromJson.checksum, equals(checksum));
      expect(fromJson, equals(manifest));
    });

    test('BackupPackage computes valid SHA-256 and detects tampering', () {
      final manifest = BackupManifest(
        merchantId: 'm-100',
        merchantName: 'محل السعادة',
        createdAt: now,
        checksum: checksum,
        entityCounts: const {'products': 2, 'customers': 1},
      );

      final package = BackupPackage(
        manifest: manifest,
        data: dummyData,
      );

      expect(package.verifyChecksum(), isTrue);

      // Tamper with data
      final tamperedData = {
        'products': [
          {'id': 'p1', 'name': 'قميص رجالي معدل', 'price': 1000},
        ],
      };
      final tamperedPackage = BackupPackage(
        manifest: manifest,
        data: tamperedData,
      );

      expect(tamperedPackage.verifyChecksum(), isFalse);
    });

    test('BackupValidationResult validates matching merchant and integrity correctly', () {
      final manifest = BackupManifest(
        merchantId: 'm-100',
        merchantName: 'محل السعادة',
        createdAt: now,
        checksum: checksum,
        entityCounts: const {'products': 2, 'customers': 1},
      );

      final package = BackupPackage(manifest: manifest, data: dummyData);

      final validResult = BackupValidationResult.success(
        package: package,
        isMerchantMatch: true,
        isSchemaSupported: true,
      );

      expect(validResult.isValid, isTrue);
      expect(validResult.isChecksumValid, isTrue);
      expect(validResult.isMerchantMatch, isTrue);
      expect(validResult.isSchemaSupported, isTrue);
      expect(validResult.canRestore, isTrue);
      expect(validResult.errorMessage, isNull);

      // Non-matching merchant
      final otherMerchantResult = BackupValidationResult.success(
        package: package,
        isMerchantMatch: false,
        isSchemaSupported: true,
        warnings: ['هذه النسخة تتبع نشاط تجاري آخر'],
      );

      expect(otherMerchantResult.canRestore, isFalse);
      expect(otherMerchantResult.isMerchantMatch, isFalse);
      expect(otherMerchantResult.warnings, isNotEmpty);
    });
  });
}
