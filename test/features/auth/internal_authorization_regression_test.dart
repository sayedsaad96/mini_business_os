import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cashier cannot mutate policy overrides, role policies, or export backups (A05, A06)', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);

    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'QA Register',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    final merchantId = owner.merchantId;
    final branchA = owner.branchId!;
    const branchB = 'qa-B';
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branchB,
        merchantId: merchantId,
        name: 'Branch B',
        branchCode: 'B',
      ),
    );
    final auth = getIt<StaffAuthService>();
    expect(await auth.switchActiveUser(userId: owner.id, pin: '7416'), isTrue);

    final staff = getIt<StaffRepository>();
    final cashier = await staff.createStaffMember(
      merchantId: merchantId,
      branchId: branchA,
      branchIds: [branchA],
      name: 'QA Cashier',
      role: UserRole.cashier,
      pin: '3827',
    );
    final policies = getIt<PolicyRepository>();
    await policies.saveStaffPolicyOverride(
      merchantId: merchantId,
      userId: cashier.id,
      maxDiscountPercent: 2,
    );

    // Owner can export backup and cannot target a user outside their merchant.
    final backup = getIt<BackupRepository>();
    final ownerSnapshot = await backup.createBackupPackage(
      merchantId: merchantId,
      branchId: branchA,
    );
    expect(ownerSnapshot.manifest.merchantId, merchantId);

    await expectLater(
      policies.saveStaffPolicyOverride(
        merchantId: merchantId,
        userId: 'non-existent-other-merchant-user',
        maxDiscountPercent: 10,
      ),
      throwsStateError,
    );

    // Switch to cashier session and verify all owner-only mutations reject.
    expect(await auth.switchActiveUser(userId: cashier.id, pin: '3827'), isTrue);
    await expectLater(
      policies.saveStaffPolicyOverride(
        merchantId: merchantId,
        userId: cashier.id,
        maxDiscountPercent: 25,
      ),
      throwsStateError,
    );
    await expectLater(
      policies.savePolicy(
        PolicyLimit(
          id: 'policy-cashier-$merchantId',
          merchantId: merchantId,
          role: UserRole.cashier,
          maxDiscountPercent: 30,
          maxRefundAmount: const Money(50000),
          maxExpenseAmount: const Money(30000),
          maxShiftVariance: const Money(10000),
        ),
      ),
      throwsStateError,
    );
    await expectLater(
      policies.savePolicies([
        PolicyLimit(
          id: 'policy-cashier-$merchantId',
          merchantId: merchantId,
          role: UserRole.cashier,
          maxDiscountPercent: 30,
          maxRefundAmount: const Money(50000),
          maxExpenseAmount: const Money(30000),
          maxShiftVariance: const Money(10000),
        ),
      ]),
      throwsStateError,
    );
    await expectLater(
      backup.createBackupPackage(merchantId: merchantId, branchId: branchA),
      throwsStateError,
    );

    final effective = await policies.getEffectivePolicyForUser(
      merchantId: merchantId,
      userId: cashier.id,
      role: UserRole.cashier,
    );
    expect(effective.maxDiscountPercent, 2);
  });
}
