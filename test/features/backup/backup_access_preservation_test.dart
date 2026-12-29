import 'dart:convert';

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
import 'package:mini_business_os/features/backup/data/services/backup_file_codec.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('encrypted restore preserves tightened branch memberships, overrides, and role policies without journal postings (A02)', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);

    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'QA Register',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    final auth = getIt<StaffAuthService>();
    expect(await auth.switchActiveUser(userId: owner.id, pin: '7416'), isTrue);

    final merchantId = owner.merchantId;
    final branchA = owner.branchId!;
    const branchB = 'qa-branch-B';
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branchB,
        merchantId: merchantId,
        name: 'Branch B',
        branchCode: 'B',
      ),
    );

    final staff = getIt<StaffRepository>();
    final cashier = await staff.createStaffMember(
      merchantId: merchantId,
      branchId: branchA,
      branchIds: [branchA, branchB],
      name: 'QA Cashier',
      role: UserRole.cashier,
      pin: '3827',
    );

    final policies = getIt<PolicyRepository>();
    await policies.savePolicy(
      PolicyLimit(
        id: 'policy-cashier-$merchantId',
        merchantId: merchantId,
        role: UserRole.cashier,
        maxDiscountPercent: 15,
        maxRefundAmount: const Money(50000),
        maxExpenseAmount: const Money(30000),
        maxShiftVariance: const Money(10000),
        emergencyManagerCapPercent: 0,
        canEditPrice: false,
        canCancelInvoice: false,
      ),
    );
    await policies.saveStaffPolicyOverride(
      merchantId: merchantId,
      userId: cashier.id,
      maxDiscountPercent: 20,
    );

    final backup = getIt<BackupRepository>();
    final snapshot = await backup.createBackupPackage(
      merchantId: merchantId,
      branchId: branchA,
    );
    const pass = 'QA fixture long temporary passphrase 2026';
    final sealed = await const BackupFileCodec().seal(snapshot, pass);

    // Tighten access without any financial journal posting.
    await staff.setBranchMemberships(userId: cashier.id, branchIds: [branchA]);
    await policies.savePolicy(
      PolicyLimit(
        id: 'policy-cashier-$merchantId',
        merchantId: merchantId,
        role: UserRole.cashier,
        maxDiscountPercent: 3,
        maxRefundAmount: const Money(20000),
        maxExpenseAmount: const Money(10000),
        maxShiftVariance: const Money(5000),
        emergencyManagerCapPercent: 0,
        canEditPrice: false,
        canCancelInvoice: false,
      ),
    );
    await policies.saveStaffPolicyOverride(
      merchantId: merchantId,
      userId: cashier.id,
      maxDiscountPercent: 2,
    );

    final checked = await backup.inspectBackupPayload(
      sealed.content,
      currentMerchantId: merchantId,
      currentBranchId: branchA,
      passphrase: pass,
    );
    expect(checked.canRestore, isTrue);
    expect(
      checked.warnings.any(
        (w) =>
            w.contains('القيود المحلية') ||
            w.contains('access restrictions will be preserved'),
      ),
      isTrue,
    );

    // The access state at restore time is authoritative, even if staff were
    // added after the operator inspected the old file.
    final newStaff = await staff.createStaffMember(
      merchantId: merchantId,
      branchId: branchA,
      branchIds: [branchA],
      name: 'New cashier',
      role: UserRole.cashier,
      pin: '8153',
    );
    await policies.saveStaffPolicyOverride(
      merchantId: merchantId,
      userId: newStaff.id,
      maxDiscountPercent: 1,
    );
    await backup.restoreFromPackage(checked.package!);

    final effectiveAfter = await policies.getEffectivePolicyForUser(
      merchantId: merchantId,
      userId: cashier.id,
      role: UserRole.cashier,
    );
    final rolePolicyAfter = await policies.getPolicyForRole(
      merchantId: merchantId,
      role: UserRole.cashier,
    );
    final membershipsAfter = await staff.getBranchMemberships(cashier.id);

    expect(membershipsAfter, [branchA]);
    expect(effectiveAfter.maxDiscountPercent, 2);
    expect(rolePolicyAfter.maxDiscountPercent, 3);
    expect(rolePolicyAfter.maxRefundAmount, const Money(20000));
    expect((await staff.getStaffById(newStaff.id))?.isActive, isTrue);
    expect(await staff.getBranchMemberships(newStaff.id), [branchA]);
    final newStaffPolicy = await policies.getEffectivePolicyForUser(
      merchantId: merchantId,
      userId: newStaff.id,
      role: UserRole.cashier,
    );
    expect(newStaffPolicy.maxDiscountPercent, 1);

    final restoreAudits = await (db.select(db.auditLogs)
          ..where((log) => log.action.equals('backup_restored')))
        .get();
    expect(restoreAudits, hasLength(1));
    final details = jsonDecode(restoreAudits.single.detailsJson!) as Map<String, dynamic>;
    expect(details['accessStatePreserved'], isTrue);
    expect(restoreAudits.single.userId, owner.id);
  });
}
