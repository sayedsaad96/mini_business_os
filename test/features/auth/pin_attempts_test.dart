import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_pin_credentials.dart';
import 'package:mini_business_os/features/auth/domain/models/pin_temporarily_blocked.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';

import '../../support/staff_pin_fixture.dart';

Matcher blockedFor(int seconds) => isA<PinTemporarilyBlocked>().having(
  (error) => error.retryAfter,
  'retryAfter',
  Duration(seconds: seconds),
);

void main() {
  late Directory directory;
  late File databaseFile;
  late AppDatabase db;
  late StaffRepositoryImpl staff;
  late StaffPinCredentials credentials;
  late DateTime now;

  void open() {
    db = AppDatabase.forTesting(NativeDatabase(databaseFile));
    staff = StaffRepositoryImpl.withClock(
      db,
      () => now,
      credentials: credentials,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('staff-pin-attempts-');
    databaseFile = File('${directory.path}/staff.sqlite');
    now = DateTime.utc(2026, 11, 20);
    credentials = newTestStaffPinCredentials();
    open();
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: 'merchant',
            merchantCode: 'M',
            businessName: 'Shop',
            businessPreset: 'general_trade',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: 'branch',
            merchantId: 'merchant',
            branchCode: 'B',
            name: 'Branch',
          ),
        );
  });

  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test(
    'failed login attempts persist after closing and reopening SQLite',
    () async {
      final cashier = await staff.createStaffMember(
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'Cashier',
        role: UserRole.cashier,
        pin: '2638',
      );
      final other = await staff.createStaffMember(
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'Other cashier',
        role: UserRole.cashier,
        pin: '3018',
      );

      final failures = await Future.wait(
        List.generate(
          5,
          (_) => staff.verifyStaffPin(id: cashier.id, pin: '9582'),
        ),
      );
      expect(failures, everyElement(isFalse));
      await db.close();
      open();

      expect(await staff.verifyStaffPin(id: other.id, pin: '3018'), isTrue);
      await expectLater(
        staff.verifyStaffPin(id: cashier.id, pin: '2638'),
        throwsA(blockedFor(30)),
      );
    },
  );

  test(
    'manager and owner reviews share the durable branch attempt limit',
    () async {
      await staff.createStaffMember(
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'Owner',
        role: UserRole.owner,
        pin: '4784',
      );
      for (var i = 0; i < 5; i++) {
        expect(
          await staff.verifyAnyManagerOrOwnerPin(
            merchantId: 'merchant',
            branchId: 'branch',
            pin: '5271',
            minimumRole: UserRole.manager,
          ),
          isNull,
        );
      }
      await db.close();
      open();

      await expectLater(
        staff.verifyAnyManagerOrOwnerPin(
          merchantId: 'merchant',
          branchId: 'branch',
          pin: '4784',
          minimumRole: UserRole.owner,
        ),
        throwsA(blockedFor(30)),
      );
    },
  );

  test(
    'unlock and sign-in share cooldown, which grows and resets after success',
    () async {
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'register',
              merchantId: 'merchant',
              branchId: const Value('branch'),
              deviceName: 'Register',
              platform: 'windows',
            ),
          );
      final owner = await staff.createStaffMember(
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'Owner',
        role: UserRole.owner,
        pin: '7618',
      );
      final auth = StaffAuthServiceImpl(
        staff,
        ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)),
      );
      addTearDown(auth.dispose);
      expect(
        await auth.switchActiveUser(userId: owner.id, pin: '7618'),
        isTrue,
      );
      auth.lockSession();
      for (var i = 0; i < 5; i++) {
        expect(await auth.unlockSession('1414'), isFalse);
      }
      now = now.add(const Duration(seconds: 29));
      await expectLater(
        auth.switchActiveUser(userId: owner.id, pin: '7618'),
        throwsA(blockedFor(1)),
      );
      expect(auth.activeSession, isNull);
      now = now.add(const Duration(seconds: 1));
      expect(await auth.unlockSession('1414'), isFalse);
      await expectLater(auth.unlockSession('7618'), throwsA(blockedFor(60)));

      var cooldown = 60;
      for (final nextDelay in [120, 240, 480, 900, 900]) {
        now = now.add(Duration(seconds: cooldown));
        expect(await auth.unlockSession('1414'), isFalse);
        await expectLater(
          auth.unlockSession('7618'),
          throwsA(blockedFor(nextDelay)),
        );
        cooldown = nextDelay;
      }
      now = now.add(Duration(seconds: cooldown));
      expect(await auth.unlockSession('7618'), isTrue);
      auth.lockSession();
      expect(await auth.unlockSession('1414'), isFalse);
      expect(await auth.unlockSession('7618'), isTrue);
    },
  );

  test(
    'portable backup omits local attempt state and restore preserves it',
    () async {
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'register',
              merchantId: 'merchant',
              branchId: const Value('branch'),
              deviceName: 'Register',
              platform: 'windows',
            ),
          );
      final owner = await staff.createStaffMember(
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'Owner',
        role: UserRole.owner,
        pin: '7618',
      );
      for (var i = 0; i < 5; i++) {
        expect(await staff.verifyStaffPin(id: owner.id, pin: '1414'), isFalse);
      }

      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      expect(
        backup.manifest.schemaVersion,
        BackupManifest.currentSchemaVersion,
      );
      expect(backup.data.keys, isNot(contains('staffPinAttempts')));
      expect(
        backup.manifest.entityCounts.keys,
        isNot(contains('staffPinAttempts')),
      );
      expect(backup.serialize(), isNot(contains('"1414"')));
      expect(backup.data['users']!.single, isNot(contains('pinHash')));
      await BackupDeserializer.forTesting(db, credentials: credentials).restore(backup);
      await expectLater(
        staff.verifyStaffPin(id: owner.id, pin: '7618'),
        throwsA(blockedFor(30)),
      );
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );
}
