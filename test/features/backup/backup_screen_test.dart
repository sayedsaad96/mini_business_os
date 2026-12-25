import 'dart:convert';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_validation_result.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';
import 'package:mini_business_os/features/backup/presentation/cubit/backup_cubit.dart';
import 'package:mini_business_os/features/backup/presentation/dialogs/backup_inspect_dialog.dart';
import 'package:mini_business_os/features/backup/presentation/dialogs/restore_confirm_dialog.dart';
import 'package:mini_business_os/features/backup/presentation/screens/backup_recovery_screen.dart';

import '../../support/staff_pin_fixture.dart';

class FakeBackupRepository implements BackupRepository {
  List<BackupManifest> manifests = [];
  bool safetySnapshotCalled = false;
  bool restoreCalled = false;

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
      merchantName: 'متجر الاختبار للنسخ',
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
    return validationResult;
  }

  @override
  Future<String> createSafetySnapshot(
    String merchantId, {
    required String passphrase,
  }) async {
    safetySnapshotCalled = true;
    return '/mock/path/safety_snapshot.mbos';
  }

  @override
  Future<void> restoreFromPackage(
    BackupPackage package, {
    bool? requireCloudReconciliation,
  }) async {
    restoreCalled = true;
  }

  @override
  Future<bool> isRestoreReconciliationPending() async => false;

  @override
  Stream<bool> watchRestoreReconciliationPending() =>
      Stream<bool>.value(false);
}

void main() {
  late AppDatabase db;
  late FakeBackupRepository fakeRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    fakeRepo = FakeBackupRepository();
    if (getIt.isRegistered<BackupCubit>()) {
      await getIt.unregister<BackupCubit>();
    }
    if (getIt.isRegistered<BackupRepository>()) {
      await getIt.unregister<BackupRepository>();
    }
    getIt.registerLazySingleton<BackupRepository>(() => fakeRepo);
    getIt.registerFactory<BackupCubit>(
      () => BackupCubit(getIt<BackupRepository>()),
    );

    final actRepo = getIt<ActivationRepository>();
    await actRepo.activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'Main POS Device',
      ownerPin: '7416',
      customPreset: BusinessPreset.clothing,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('BackupRecoveryScreen Widget Tests', () {
    testWidgets(
      'renders header, security status, action buttons and empty history',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: BackupRecoveryScreen()),
        );

        await tester.pumpAndSettle();

        // Verify AppBar Title
        expect(find.text('النسخ الاحتياطي وحماية البيانات'), findsOneWidget);

        // Verify Security Card
        expect(find.text('مركز حماية ونقل البيانات'), findsOneWidget);

        // Verify Action Buttons
        expect(find.text('إنشاء نسخة احتياطية الآن'), findsOneWidget);
        expect(find.text('استيراد واستعادة من ملف'), findsOneWidget);

        // Verify Empty History State
        expect(
          find.text('سجل النسخ الاحتياطية على هذا الجهاز'),
          findsOneWidget,
        );
        expect(
          find.text('لا توجد نسخ احتياطية مسجلة محلياً حتى الآن.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'tapping create backup button initiates backup creation and displays success',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: BackupRecoveryScreen()),
        );

        await tester.pumpAndSettle();

        // Tap create backup button
        final createBtn = find.byKey(const Key('create_backup_button'));
        expect(createBtn, findsOneWidget);
        await tester.tap(createBtn);

        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(const Key('backup_passphrase')),
                  matching: find.byType(TextField),
                ),
              )
              .obscureText,
          isTrue,
        );
        await tester.enterText(
          find.byKey(const Key('backup_passphrase')),
          'long passphrase',
        );
        await tester.enterText(
          find.byKey(const Key('backup_passphrase_confirm')),
          'long passphrase',
        );
        await tester.tap(find.text('متابعة'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 1));

        // Verify SnackBar success message
        expect(
          find.textContaining('تم إنشاء النسخة الاحتياطية بنجاح'),
          findsOneWidget,
        );

        // Verify history now shows 1 backup item
        expect(find.text('1 نسخة'), findsOneWidget);
        expect(find.text('فحص واستعادة'), findsOneWidget);
      },
    );

    testWidgets('tapping import button opens import input dialog', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(const MaterialApp(home: BackupRecoveryScreen()));

      await tester.pumpAndSettle();

      // Tap import button
      final restoreBtn = find.byKey(const Key('restore_backup_button'));
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();

      // Verify dialog is opened
      expect(find.text('استيراد نسخة احتياطية'), findsOneWidget);
      expect(find.text('فحص ومتابعة'), findsOneWidget);
      expect(find.text('إلغاء'), findsOneWidget);
    });
  });

  group('BackupInspectDialog & RestoreConfirmDialog Widget Tests', () {
    testWidgets(
      'BackupInspectDialog displays metadata, integrity badge, and counts',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final checksum = BackupPackage.computeChecksum(const {});
        final manifest = BackupManifest(
          schemaVersion: 1,
          createdAt: DateTime(2026, 9, 10, 15, 30),
          merchantId: 'm-99',
          merchantName: 'متجر الصفوة للملابس',
          branchName: 'الفرع الرئيسي',
          checksum: checksum,
          entityCounts: const {'products': 12, 'customers': 4, 'sales': 8},
        );
        final package = BackupPackage(manifest: manifest, data: const {});
        final validation = BackupValidationResult.success(
          package: package,
          isMerchantMatch: true,
          isSchemaSupported: true,
        );

        bool proceedTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BackupInspectDialog(
                validation: validation,
                onProceedToRestore: () {
                  proceedTapped = true;
                },
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('معاينة وفحص النسخة الاحتياطية'), findsOneWidget);
        expect(find.text('متجر الصفوة للملابس'), findsOneWidget);
        expect(
          find.text('البصمة الرقمية (SHA-256) سليمة وموثوقة'),
          findsOneWidget,
        );
        expect(find.text('المنتجات: 12'), findsOneWidget);
        expect(find.text('العملاء: 4'), findsOneWidget);
        expect(find.text('المبيعات: 8'), findsOneWidget);

        final proceedBtn = find.text('متابعة للاستعادة');
        expect(proceedBtn, findsOneWidget);
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();

        expect(proceedTapped, isTrue);
      },
    );

    testWidgets(
      'RestoreConfirmDialog displays destructive warning and triggers confirmation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        bool confirmed = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RestoreConfirmDialog(
                merchantName: 'متجر الصفوة للملابس',
                isMerchantMatch: true,
                onConfirmRestore: () {
                  confirmed = true;
                },
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('تأكيد استعادة البيانات'), findsOneWidget);
        expect(
          find.textContaining('إجراء نهائي لا يمكن التراجع عنه بسهولة'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'أمان تلقائي: سيقوم النظام بحفظ نسخة أمان احتياطية فورية',
          ),
          findsOneWidget,
        );

        final confirmBtn = find.text('تأكيد الاستعادة الآن');
        expect(confirmBtn, findsOneWidget);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(confirmed, isTrue);
      },
    );
  });
}
