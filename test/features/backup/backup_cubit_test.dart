import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_validation_result.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';
import 'package:mini_business_os/features/backup/presentation/cubit/backup_cubit.dart';
import 'package:mini_business_os/features/backup/presentation/cubit/backup_state.dart';

class FakeBackupRepository implements BackupRepository {
  List<BackupManifest> manifests = [];
  bool throwOnCreate = false;
  bool throwOnRestore = false;
  bool safetySnapshotCalled = false;
  bool restoreCalled = false;
  String? inspectedBranch;
  String? inspectedPassphrase;
  String? safetyPassphrase;

  late BackupValidationResult validationResult;

  FakeBackupRepository() {
    validationResult = const BackupValidationResult(
      isValid: true,
      isChecksumValid: true,
      isSchemaSupported: true,
      isMerchantMatch: true,
      warnings: [],
    );
  }

  @override
  Future<BackupPackage> createBackupPackage({
    required String merchantId,
    String? branchId,
  }) async {
    if (throwOnCreate) throw Exception('Failed to create backup package');
    final data = {
      'products': [
        {'id': 'p1', 'name': 'قميص'},
      ],
    };
    final checksum = BackupPackage.computeChecksum(data);
    final manifest = BackupManifest(
      schemaVersion: 1,
      createdAt: DateTime.now(),
      merchantId: merchantId,
      merchantName: 'متجر الاختبار',
      branchId: branchId,
      branchName: 'الفرع الرئيسي',
      checksum: checksum,
      entityCounts: {'products': 1},
    );
    final package = BackupPackage(manifest: manifest, data: data);
    validationResult = BackupValidationResult.success(
      package: package,
      isMerchantMatch: true,
      isSchemaSupported: true,
    );
    return package;
  }

  @override
  Future<String> saveBackupToFile(
    BackupPackage package, {
    required String passphrase,
    String? customDirectory,
  }) async {
    manifests.insert(0, package.manifest);
    return '/mock/path/backup_${package.manifest.merchantId}.mbos';
  }

  @override
  Future<List<BackupManifest>> getLocalBackupsHistory(String merchantId) async {
    return List.from(manifests);
  }

  @override
  Future<String?> readBackupFileContent(BackupManifest manifest) async {
    return jsonEncode({
      'manifest': manifest.toJson(),
      'data': {'products': []},
    });
  }

  @override
  Future<BackupValidationResult> inspectBackupPayload(
    String jsonContent, {
    required String currentMerchantId,
    String? currentBranchId,
    String? passphrase,
  }) async {
    inspectedBranch = currentBranchId;
    inspectedPassphrase = passphrase;
    return validationResult;
  }

  @override
  Future<String> createSafetySnapshot(
    String merchantId, {
    required String passphrase,
  }) async {
    safetySnapshotCalled = true;
    safetyPassphrase = passphrase;
    return '/mock/path/safety_snapshot.mbos';
  }

  @override
  Future<void> restoreFromPackage(
    BackupPackage package, {
    bool? requireCloudReconciliation,
  }) async {
    if (throwOnRestore) throw Exception('DB constraint error during restore');
    restoreCalled = true;
  }

  @override
  Future<bool> isRestoreReconciliationPending() async => false;

  @override
  Stream<bool> watchRestoreReconciliationPending() =>
      Stream<bool>.value(false);
}

void main() {
  late FakeBackupRepository repo;
  late BackupCubit cubit;

  setUp(() {
    repo = FakeBackupRepository();
    cubit = BackupCubit(repo);
  });

  tearDown(() {
    cubit.close();
  });

  group('BackupCubit Unit Tests', () {
    test('initial state has idle status and empty history', () {
      expect(cubit.state.status, equals(BackupStatus.idle));
      expect(cubit.state.backupsHistory, isEmpty);
      expect(cubit.state.activePackage, isNull);
    });

    test('loadBackupsHistory updates backupsHistory', () async {
      repo.manifests = [
        BackupManifest(
          schemaVersion: 1,
          createdAt: DateTime.now(),
          merchantId: 'm-1',
          merchantName: 'متجر النور',
          checksum: 'abc',
          entityCounts: {'products': 10},
        ),
      ];

      await cubit.loadBackupsHistory('m-1');

      expect(cubit.state.status, equals(BackupStatus.idle));
      expect(cubit.state.backupsHistory.length, equals(1));
      expect(cubit.state.lastBackupDate, isNotNull);
    });

    test('createBackup creates package and emits success', () async {
      final filePath = await cubit.createBackup(
        merchantId: 'm-1',
        passphrase: 'long passphrase',
        branchId: 'b-1',
      );

      expect(filePath, isNotNull);
      expect(cubit.state.status, equals(BackupStatus.success));
      expect(
        cubit.state.successMessage,
        contains('تم إنشاء النسخة الاحتياطية'),
      );
      expect(cubit.state.backupsHistory.length, equals(1));
    });

    test('createBackup emits error status on failure', () async {
      repo.throwOnCreate = true;

      final filePath = await cubit.createBackup(
        merchantId: 'm-1',
        passphrase: 'long passphrase',
      );

      expect(filePath, isNull);
      expect(cubit.state.status, equals(BackupStatus.error));
      expect(cubit.state.errorMessage, contains('فشل إنشاء'));
    });

    test(
      'inspectBackupPayload sets activePackage and validation on success',
      () async {
        final pkg = await repo.createBackupPackage(merchantId: 'm-1');
        final jsonStr = jsonEncode(pkg.toJson());

        await cubit.inspectBackupPayload(jsonStr, currentMerchantId: 'm-1');

        expect(cubit.state.status, equals(BackupStatus.inspected));
        expect(cubit.state.activePackage, isNotNull);
        expect(cubit.state.activePackage!.manifest.merchantId, equals('m-1'));
        expect(cubit.state.activeValidation, isNotNull);
        expect(cubit.state.activeValidation!.canRestore, isTrue);
      },
    );

    test(
      'restoreFromActivePackage creates safety snapshot and restores',
      () async {
        final pkg = await repo.createBackupPackage(merchantId: 'm-1');
        final jsonStr = jsonEncode(pkg.toJson());

        await cubit.inspectBackupPayload(jsonStr, currentMerchantId: 'm-1');
        expect(cubit.state.activePackage, isNotNull);

        final result = await cubit.restoreFromActivePackage(
          merchantId: 'm-1',
          passphrase: 'long passphrase',
        );

        expect(result, isTrue);
        expect(repo.safetySnapshotCalled, isTrue);
        expect(repo.safetyPassphrase, 'long passphrase');
        expect(repo.restoreCalled, isTrue);
        expect(cubit.state.status, equals(BackupStatus.success));
        expect(cubit.state.successMessage, contains('استعادة كافة البيانات'));
        expect(cubit.state.safetySnapshotPath, isNotNull);
        expect(cubit.state.activePackage, isNull);
      },
    );

    test('restoreFromActivePackage rejects invalid validation without forceOverride', () async {
      final pkg = await repo.createBackupPackage(merchantId: 'm-1');
      repo.validationResult = BackupValidationResult(
        isValid: true,
        isChecksumValid: false,
        isSchemaSupported: true,
        isMerchantMatch: true,
        package: pkg,
        manifest: pkg.manifest,
        errorMessage: 'تطابق البصمة الإلكترونية غير سليم',
      );

      final jsonStr = jsonEncode(pkg.toJson());

      await cubit.inspectBackupPayload(
        jsonStr,
        currentMerchantId: 'm-different',
      );
      final result = await cubit.restoreFromActivePackage(
        merchantId: 'm-different',
        passphrase: 'long passphrase',
      );

      expect(result, isFalse);
      expect(repo.restoreCalled, isFalse);
      expect(cubit.state.status, equals(BackupStatus.error));
      expect(cubit.state.errorMessage, contains('لا يمكن الاستعادة'));
    });

    test('passes branch and passphrase to inspection', () async {
      await repo.createBackupPackage(merchantId: 'm-1');
      await cubit.inspectBackupPayload(
        'payload',
        currentMerchantId: 'm-1',
        currentBranchId: 'b-1',
        passphrase: 'secret',
      );
      expect(repo.inspectedBranch, 'b-1');
      expect(repo.inspectedPassphrase, 'secret');
    });

    test('invalid inspection clears previously selected package', () async {
      final pkg = await repo.createBackupPackage(merchantId: 'm-1');
      await cubit.inspectBackupPayload(
        jsonEncode(pkg.toJson()),
        currentMerchantId: 'm-1',
      );
      repo.validationResult = const BackupValidationResult(
        isValid: false,
        isChecksumValid: false,
        isSchemaSupported: false,
        isMerchantMatch: false,
      );
      await cubit.inspectBackupPayload('invalid', currentMerchantId: 'm-1');
      expect(cubit.state.activePackage, isNull);
    });

    test(
      'clearInspected resets activePackage and sets status to idle',
      () async {
        final pkg = await repo.createBackupPackage(merchantId: 'm-1');
        await cubit.inspectBackupPayload(
          jsonEncode(pkg.toJson()),
          currentMerchantId: 'm-1',
        );
        expect(cubit.state.activePackage, isNotNull);

        cubit.clearInspected();

        expect(cubit.state.activePackage, isNull);
        expect(cubit.state.status, equals(BackupStatus.idle));
      },
    );
  });
}
