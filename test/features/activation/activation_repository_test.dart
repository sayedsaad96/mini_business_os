import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';

void main() {
  late AppDatabase db;
  late ActivationRepositoryImpl repository;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = ActivationRepositoryImpl(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('ActivationRepositoryImpl', () {
    test('initially reports unactivated device', () async {
      final isActivated = await repository.isDeviceActivated();
      expect(isActivated, isFalse);

      final device = await repository.getActiveDevice();
      expect(device, isNull);

      final merchant = await repository.getActiveMerchant();
      expect(merchant, isNull);
    });

    test('activates device and persists merchant, branch, device and audit log atomically', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'كاشير الفرع الرئيسي 1',
      );

      final isActivated = await repository.isDeviceActivated();
      expect(isActivated, isTrue);

      final merchant = await repository.getActiveMerchant();
      expect(merchant, isNotNull);
      expect(merchant!.businessName, 'محل البركة لمستلزمات الملابس');
      expect(merchant.businessPreset, 'garment_supplies');

      final branch = await repository.getActiveBranch();
      expect(branch, isNotNull);
      expect(branch!.name, 'الفرع الرئيسي (الأزهر)');

      final device = await repository.getActiveDevice();
      expect(device, isNotNull);
      expect(device!.deviceName, 'كاشير الفرع الرئيسي 1');
      expect(device.isActive, isTrue);

      final logs = await db.select(db.auditLogs).get();
      expect(logs.length, 1);
      expect(logs.first.action, 'device_activated');
      expect(logs.first.entityId, device.id);
    });

    test('custom preset overrides default when activating', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'POS 2',
        customPreset: BusinessPreset.generalTrade,
      );

      final merchant = await repository.getActiveMerchant();
      expect(merchant!.businessPreset, 'general_trade');
    });

    test('operating scope is selected from the active device', () async {
      await db.into(db.merchants).insert(MerchantsCompanion.insert(
        id: 'stored-merchant', merchantCode: 'OLD', businessName: 'Stored merchant',
        businessPreset: 'general_trade',
      ));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'stored-branch', merchantId: 'stored-merchant', branchCode: 'OLD',
        name: 'Stored branch',
      ));
      await repository.activateDevice(activationCode: 'ACT-GARMENT-2026', deviceName: 'Register');
      final device = (await repository.getActiveDevice())!;

      expect((await repository.getActiveMerchant())?.id, device.merchantId);
      expect((await repository.getActiveBranch())?.id, device.branchId);
    });

    test('fails on invalid activation code without modifying DB', () async {
      expect(
        () => repository.activateDevice(
          activationCode: 'BAD',
          deviceName: 'POS 3',
        ),
        throwsArgumentError,
      );

      final isActivated = await repository.isDeviceActivated();
      expect(isActivated, isFalse);
    });
  });
}
