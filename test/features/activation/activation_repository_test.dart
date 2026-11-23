import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late ActivationRepositoryImpl repository;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db));
  });

  tearDown(() async {
    await db.close();
  });

  group('ActivationRepositoryImpl', () {
    test('demo storage is separated from existing production files and credentials', () {
      const demo = ActivationMode.demo;
      const production = ActivationMode.production;
      expect(demo.databaseFileName, isNot(production.databaseFileName));
      expect(demo.backupsDirectory, isNot(production.backupsDirectory));
      expect(demo.staffPinStorageKey, isNot(production.staffPinStorageKey));
      expect(production.databaseFileName, 'mini_business_os.sqlite');
      expect(production.staffPinStorageKey, 'staff.pin.installation.v1');
    });

    test('production activation refuses local codes and previously saved demo access', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'Existing demo',
        ownerPin: '7416',
      );
      final existing = await db.select(db.devices).getSingle();
      final production = ActivationRepositoryImpl(db, mode: ActivationMode.production);
      expect(await production.isDeviceActivated(), isFalse);
      expect(await production.getActiveDevice(), isNull);
      expect(await production.getActiveMerchant(), isNull);
      expect(await production.getActiveBranch(), isNull);

      for (final code in ['ACT-GARMENT-2026', 'unverified-production-value']) {
        await expectLater(
          production.activateDevice(
            activationCode: code,
            deviceName: 'Register',
            ownerPin: '7416',
          ),
          throwsA(isA<StateError>().having(
            (error) => error.message,
            'message',
            productionActivationUnavailableMessage,
          )),
        );
      }
      expect(await db.select(db.devices).getSingle(), existing);
      expect(await db.select(db.users).get(), hasLength(1));
      expect(await db.select(db.auditLogs).get(), hasLength(1));
    });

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
        ownerPin: '7416',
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
      expect(logs.first.detailsJson, isNot(contains('ACT-GARMENT-2026')));
    });

    test('enrolls the owner with a branch-bound PIN', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'Register',
        ownerPin: '1234',
      );
      final user = (await db.select(db.users).get()).single;
      expect(user.branchId, (await repository.getActiveBranch())!.id);
      expect(user.pinHash, isNot('1234'));
      expect(user.isActive, isTrue);
    });

    test('rejects the default owner PIN without activating', () async {
      await expectLater(
        repository.activateDevice(
          activationCode: 'ACT-GARMENT-2026',
          deviceName: 'Register',
          ownerPin: '0000',
        ),
        throwsArgumentError,
      );
      expect(await repository.isDeviceActivated(), isFalse);
      expect(await db.select(db.merchants).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
    });

    test(
      'repeated activation preserves the original device and owner',
      () async {
        await repository.activateDevice(
          activationCode: 'ACT-GARMENT-2026',
          deviceName: 'Original',
          ownerPin: '7416',
        );
        await expectLater(
          repository.activateDevice(
            activationCode: 'ACT-SUPERMARKET-2026',
            deviceName: 'Second',
            ownerPin: '2264',
          ),
          throwsStateError,
        );
        expect((await repository.getActiveDevice())?.deviceName, 'Original');
        expect(await db.select(db.merchants).get(), hasLength(1));
        expect(await db.select(db.users).get(), hasLength(1));
      },
    );

    test('fails closed when more than one device is active', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'One',
        ownerPin: '7416',
      );
      final device = (await repository.getActiveDevice())!;
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'second',
              merchantId: device.merchantId,
              deviceName: 'Two',
              platform: 'test',
            ),
          );
      await expectLater(repository.getActiveDevice(), throwsStateError);
      await expectLater(repository.isDeviceActivated(), throwsStateError);
    });

    test('custom preset overrides default when activating', () async {
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'POS 2',
        ownerPin: '7416',
        customPreset: BusinessPreset.generalTrade,
      );

      final merchant = await repository.getActiveMerchant();
      expect(merchant!.businessPreset, 'general_trade');
    });

    test('operating scope is selected from the active device', () async {
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: 'stored-merchant',
              merchantCode: 'OLD',
              businessName: 'Stored merchant',
              businessPreset: 'general_trade',
            ),
          );
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'stored-branch',
              merchantId: 'stored-merchant',
              branchCode: 'OLD',
              name: 'Stored branch',
            ),
          );
      await repository.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'Register',
        ownerPin: '7416',
      );
      final device = (await repository.getActiveDevice())!;

      expect((await repository.getActiveMerchant())?.id, device.merchantId);
      expect((await repository.getActiveBranch())?.id, device.branchId);
    });

    test('fails on invalid activation code without modifying DB', () async {
      expect(
        () => repository.activateDevice(
          activationCode: 'BAD',
          deviceName: 'POS 3',
          ownerPin: '7416',
        ),
        throwsArgumentError,
      );

      final isActivated = await repository.isDeviceActivated();
      expect(isActivated, isFalse);
    });

    test('an unrecognized code cannot create a local business or owner', () async {
      await expectLater(
        repository.activateDevice(
          activationCode: 'unrecognized-code-with-enough-characters',
          deviceName: 'Register',
          ownerPin: '7416',
        ),
        throwsArgumentError,
      );
      expect(await db.select(db.merchants).get(), isEmpty);
      expect(await db.select(db.branches).get(), isEmpty);
      expect(await db.select(db.devices).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
      expect(await db.select(db.auditLogs).get(), isEmpty);
    });
  });
}
