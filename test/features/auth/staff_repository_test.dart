import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late StaffRepositoryImpl staffRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    staffRepo = StaffRepositoryImpl(
      db,
      credentials: testStaffPinCredentials(db),
    );

    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: 'm-1',
            merchantCode: 'M-01',
            businessName: 'متجر النجاح',
            businessPreset: 'general_retail',
          ),
        );

    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: 'b-1',
            branchCode: 'B-01',
            merchantId: 'm-1',
            name: 'فرع الدقي',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('StaffRepositoryImpl Integration Tests', () {
    test(
      'employees with the same PIN get different stored verifiers',
      () async {
        for (final name in ['First employee', 'Second employee']) {
          await staffRepo.createStaffMember(
            merchantId: 'm-1',
            branchId: 'b-1',
            name: name,
            role: UserRole.cashier,
            pin: '7416',
          );
        }
        final users = await db.select(db.users).get();
        expect(users.map((user) => user.pinHash).toSet(), hasLength(2));
        for (final user in users) {
          expect(
            await staffRepo.verifyStaffPin(id: user.id, pin: '7416'),
            isTrue,
          );
        }
      },
    );

    test(
      'only correct proof upgrades a legacy PIN and preserves the user',
      () async {
        const pin = '3852';
        final legacy = sha256
            .convert(utf8.encode('$pin:mini_pos_salt_2026'))
            .toString();
        await db
            .into(db.users)
            .insert(
              UsersCompanion.insert(
                id: 'legacy',
                merchantId: 'm-1',
                branchId: const Value('b-1'),
                name: 'Legacy owner',
                role: 'owner',
                pinHash: legacy,
              ),
            );

        expect(
          await staffRepo.verifyStaffPin(id: 'legacy', pin: '1280'),
          isFalse,
        );
        expect(
          await staffRepo.verifyStaffPin(
            id: 'legacy',
            pin: pin,
            merchantId: 'm-1',
            branchId: 'other-branch',
          ),
          isFalse,
        );
        expect((await db.select(db.users).getSingle()).pinHash, legacy);
        expect(await staffRepo.verifyStaffPin(id: 'legacy', pin: pin), isTrue);
        final upgraded = await db.select(db.users).getSingle();
        expect(upgraded.pinHash, isNot(legacy));
        expect(upgraded.id, 'legacy');
        expect(upgraded.role, 'owner');
        expect(await staffRepo.verifyStaffPin(id: 'legacy', pin: pin), isTrue);
      },
    );

    test('PIN login creates a scoped session and lock removes it', () async {
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'device',
              merchantId: 'm-1',
              branchId: const Value('b-1'),
              deviceName: 'Device',
              platform: 'test',
            ),
          );
      final user = await staffRepo.createStaffMember(
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'Staff',
        role: UserRole.cashier,
        pin: '1234',
      );
      final auth = StaffAuthServiceImpl(
        staffRepo,
        ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)),
      );
      expect(auth.isLocked, isTrue);
      expect(await auth.switchActiveUser(userId: user.id, pin: '1234'), isTrue);
      final session = auth.activeSession!;
      expect(session.userId, user.id);
      expect(session.branchId, 'b-1');
      auth.lockSession();
      expect(auth.activeSession, isNull);
      expect(await auth.unlockSession('1234'), isTrue);
      expect(auth.activeSession!.id, isNot(session.id));
      auth.dispose();
    });
    test('createStaffMember securely hashes PIN and inserts user', () async {
      final user = await staffRepo.createStaffMember(
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'كاشير تجريبي',
        role: UserRole.cashier,
        pin: '1234',
      );

      expect(user.name, 'كاشير تجريبي');
      expect(user.role, UserRole.cashier);
      expect(user.branchId, 'b-1');

      // Verify PIN verification works
      final isCorrect = await staffRepo.verifyStaffPin(
        id: user.id,
        pin: '1234',
      );
      expect(isCorrect, isTrue);

      final isWrong = await staffRepo.verifyStaffPin(id: user.id, pin: '9999');
      expect(isWrong, isFalse);
    });

    test('verifyAnyManagerOrOwnerPin finds approving manager PIN', () async {
      await staffRepo.createStaffMember(
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'مدير الفرع',
        role: UserRole.manager,
        pin: '5555',
      );

      final manager = await staffRepo.verifyAnyManagerOrOwnerPin(
        merchantId: 'm-1',
        pin: '5555',
        minimumRole: UserRole.manager,
      );

      expect(manager, isNotNull);
      expect(manager!.name, 'مدير الفرع');
      expect(manager.role, UserRole.manager);

      // Wrong PIN should return null
      final invalid = await staffRepo.verifyAnyManagerOrOwnerPin(
        merchantId: 'm-1',
        pin: '0000',
        minimumRole: UserRole.manager,
      );
      expect(invalid, isNull);
    });

    test('getStaffMembers filters by branch and active status', () async {
      await staffRepo.createStaffMember(
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'موظف 1',
        role: UserRole.cashier,
        pin: '1111',
      );

      await staffRepo.createStaffMember(
        merchantId: 'm-1',
        branchId: 'b-other',
        name: 'موظف فرع آخر',
        role: UserRole.cashier,
        pin: '2222',
      );

      await staffRepo.createStaffMember(
        merchantId: 'm-1',
        name: 'Unassigned',
        role: UserRole.owner,
        pin: '3333',
      );

      final branchStaff = await staffRepo.getStaffMembers(
        merchantId: 'm-1',
        branchId: 'b-1',
      );

      expect(branchStaff.length, 1);
      expect(branchStaff.first.name, 'موظف 1');
    });
  });
}
