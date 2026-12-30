import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/files/export_destination.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_action.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_evaluation.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/approval_service.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_access_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/reports/presentation/screens/reports_dashboard_screen.dart';

import '../../support/staff_pin_fixture.dart';

const _expectedMatrix = <UserRole, Set<AppCapability>>{
  UserRole.owner: {
    AppCapability.viewHome,
    AppCapability.viewProducts,
    AppCapability.manageProducts,
    AppCapability.viewInventory,
    AppCapability.manageInventory,
    AppCapability.viewManufacturing,
    AppCapability.manageManufacturing,
    AppCapability.viewParties,
    AppCapability.manageParties,
    AppCapability.createSale,
    AppCapability.viewSales,
    AppCapability.createPurchase,
    AppCapability.viewPurchases,
    AppCapability.recordReceipt,
    AppCapability.recordDisbursement,
    AppCapability.viewExpenses,
    AppCapability.createExpense,
    AppCapability.reverseExpense,
    AppCapability.manageShifts,
    AppCapability.viewReturns,
    AppCapability.createReturn,
    AppCapability.createExchange,
    AppCapability.viewReports,
    AppCapability.viewProfitReports,
    AppCapability.exportReports,
    AppCapability.manageStaff,
    AppCapability.managePolicies,
    AppCapability.viewAuditLogs,
    AppCapability.manageBackupRestore,
    AppCapability.viewOwnerControl,
    AppCapability.manageSettings,
  },
  UserRole.manager: {
    AppCapability.viewHome,
    AppCapability.viewProducts,
    AppCapability.manageProducts,
    AppCapability.viewInventory,
    AppCapability.manageInventory,
    AppCapability.viewManufacturing,
    AppCapability.manageManufacturing,
    AppCapability.viewParties,
    AppCapability.manageParties,
    AppCapability.createSale,
    AppCapability.viewSales,
    AppCapability.createPurchase,
    AppCapability.viewPurchases,
    AppCapability.recordReceipt,
    AppCapability.recordDisbursement,
    AppCapability.viewExpenses,
    AppCapability.createExpense,
    AppCapability.manageShifts,
    AppCapability.viewReturns,
    AppCapability.createReturn,
    AppCapability.createExchange,
    AppCapability.viewReports,
    AppCapability.viewProfitReports,
    AppCapability.exportReports,
  },
  UserRole.cashier: {
    AppCapability.viewHome,
    AppCapability.viewProducts,
    AppCapability.viewInventory,
    AppCapability.viewParties,
    AppCapability.createSale,
    AppCapability.viewSales,
    AppCapability.recordReceipt,
    AppCapability.viewExpenses,
    AppCapability.createExpense,
    AppCapability.manageShifts,
    AppCapability.viewReturns,
    AppCapability.createReturn,
    AppCapability.createExchange,
  },
  UserRole.accountant: {
    AppCapability.viewHome,
    AppCapability.viewProducts,
    AppCapability.viewInventory,
    AppCapability.viewManufacturing,
    AppCapability.viewParties,
    AppCapability.manageParties,
    AppCapability.viewSales,
    AppCapability.createPurchase,
    AppCapability.viewPurchases,
    AppCapability.recordReceipt,
    AppCapability.recordDisbursement,
    AppCapability.viewExpenses,
    AppCapability.createExpense,
    AppCapability.manageShifts,
    AppCapability.viewReturns,
    AppCapability.createReturn,
    AppCapability.viewReports,
    AppCapability.viewProfitReports,
    AppCapability.exportReports,
  },
  UserRole.viewer: {
    AppCapability.viewHome,
    AppCapability.viewProducts,
    AppCapability.viewInventory,
    AppCapability.viewManufacturing,
    AppCapability.viewParties,
    AppCapability.viewSales,
    AppCapability.viewPurchases,
    AppCapability.viewExpenses,
    AppCapability.viewReturns,
    AppCapability.viewReports,
  },
};

void main() {
  late AppDatabase db;
  late Merchant merchant;
  late Branch branchA;
  late String ownerId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Branch A Register',
      ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );
    merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    branchA = (await getIt<ActivationRepository>().getActiveBranch())!;
    ownerId = (await db.select(db.users).get())
        .singleWhere((row) => row.role == 'owner')
        .id;
  });

  tearDown(() async => db.close());

  Future<void> signInOwner() async {
    final ok = await getIt<StaffAuthService>().switchActiveUser(
      userId: ownerId,
      pin: '7416',
    );
    expect(ok, isTrue);
  }

  test('explicit capability matrix allows and denies all 31 capabilities across 5 roles', () async {
    expect(AppCapability.values.length, 31);
    await signInOwner();
    final staffRepo = getIt<StaffRepository>();
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();

    for (final role in UserRole.values) {
      final expected = _expectedMatrix[role]!;
      expect(capabilitiesForRole(role), equals(expected), reason: 'matrix mismatch for $role');

      String userId;
      String pin;
      if (role == UserRole.owner) {
        userId = ownerId;
        pin = '7416';
      } else {
        await signInOwner();
        pin = '82${role.index}9';
        final created = await staffRepo.createStaffMember(
          merchantId: merchant.id,
          branchId: branchA.id,
          name: 'Staff ${role.name}',
          role: role,
          pin: pin,
        );
        userId = created.id;
      }

      expect(await auth.switchActiveUser(userId: userId, pin: pin), isTrue);
      for (final cap in AppCapability.values) {
        expect(
          authorizer.canAccess(cap, branchId: branchA.id),
          expected.contains(cap),
          reason: 'canAccess(${role.name}, ${cap.name})',
        );
        if (expected.contains(cap)) {
          await authorizer.requireCapability(
            cap,
            merchantId: merchant.id,
            branchId: branchA.id,
          );
        } else {
          await expectLater(
            authorizer.requireCapability(
              cap,
              merchantId: merchant.id,
              branchId: branchA.id,
            ),
            throwsStateError,
            reason: 'expected deny for ${role.name} -> ${cap.name}',
          );
        }
      }
    }
  });

  test('repositories fail closed when locked, wrong role, or wrong branch', () async {
    final products = getIt<ProductRepository>();
    final inventory = getIt<InventoryRepository>();
    final parties = getIt<PartyRepository>();
    final reports = getIt<ReportRepository>();

    // Provisioning seeders stay allowed before sign-in.
    await products.seedDefaultsIfEmpty(
      BusinessPreset.garmentSupplies,
      merchantId: merchant.id,
      branchId: branchA.id,
    );
    await parties.seedDefaultPartiesIfEmpty(merchant.id, branchA.id);

    // Locked session denies direct repository reads and writes.
    await expectLater(
      products.getProducts(merchantId: merchant.id, branchId: branchA.id),
      throwsStateError,
    );
    await expectLater(
      inventory.getStockLevels(branchA.id),
      throwsStateError,
    );
    await expectLater(
      parties.getCustomers(merchantId: merchant.id, branchId: branchA.id),
      throwsStateError,
    );
    await expectLater(
      reports.getDailyClosingSummary(
        merchantId: merchant.id,
        branchId: branchA.id,
        date: DateTime.now(),
      ),
      throwsStateError,
    );

    // Cashier allowed reads, denied writes/reports/profit.
    await signInOwner();
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Cashier One',
      role: UserRole.cashier,
      pin: '5839',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: cashier.id, pin: '5839'),
      isTrue,
    );
    expect(
      await products.getCategories(merchantId: merchant.id, branchId: branchA.id),
      isNotEmpty,
    );
    await expectLater(
      products.createCategory('Forbidden', merchantId: merchant.id, branchId: branchA.id),
      throwsStateError,
    );
    await expectLater(
      inventory.adjustStock(
        branchId: branchA.id,
        productId: 'p-none',
        actualQuantity: const Quantity(1),
        reason: 'test',
        userId: cashier.id,
      ),
      throwsStateError,
    );
    await expectLater(
      parties.saveCustomer(
        Customer(id: 'c-denied', merchantId: merchant.id, name: 'No'),
        branchId: branchA.id,
      ),
      throwsStateError,
    );
    await expectLater(
      reports.getDailyClosingSummary(
        merchantId: merchant.id,
        branchId: branchA.id,
        date: DateTime.now(),
      ),
      throwsStateError,
    );
    await expectLater(
      reports.getProfitLossReport(
        merchantId: merchant.id,
        branchId: branchA.id,
        startDate: DateTime(2026),
        endDate: DateTime(2026, 1, 2),
      ),
      throwsStateError,
    );

    // Viewer can read daily summary but cannot read Profit & Loss.
    await signInOwner();
    final viewer = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Viewer One',
      role: UserRole.viewer,
      pin: '6194',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: viewer.id, pin: '6194'),
      isTrue,
    );
    expect(
      await reports.getDailyClosingSummary(
        merchantId: merchant.id,
        branchId: branchA.id,
        date: DateTime.now(),
      ),
      isNotNull,
    );
    await expectLater(
      reports.getProfitLossReport(
        merchantId: merchant.id,
        branchId: branchA.id,
        startDate: DateTime(2026),
        endDate: DateTime(2026, 1, 2),
      ),
      throwsStateError,
    );

    // Wrong branch denied even for owner on Branch A device.
    await signInOwner();
    await expectLater(
      products.getProducts(merchantId: merchant.id, branchId: 'other-branch'),
      throwsStateError,
    );
  });

  test('explicit multi-branch memberships grant assigned branches and deny unassigned or null branch', () async {
    await signInOwner();
    await db.into(db.branches).insert(BranchesCompanion.insert(
      id: 'b-2',
      merchantId: merchant.id,
      branchCode: 'B2',
      name: 'Branch B',
    ));
    await db.into(db.branches).insert(BranchesCompanion.insert(
      id: 'b-3',
      merchantId: merchant.id,
      branchCode: 'B3',
      name: 'Branch C',
    ));
    final staffRepo = getIt<StaffRepository>();
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();

    final multi = await staffRepo.createStaffMember(
      merchantId: merchant.id,
      branchIds: [branchA.id, 'b-2'],
      name: 'Multi Manager',
      role: UserRole.manager,
      pin: '4729',
    );
    expect(
      await staffRepo.getBranchMemberships(multi.id),
      unorderedEquals([branchA.id, 'b-2']),
    );
    expect(await auth.switchActiveUser(userId: multi.id, pin: '4729'), isTrue);
    expect(authorizer.canAccess(AppCapability.viewProducts, branchId: branchA.id), isTrue);
    expect(authorizer.canAccess(AppCapability.viewProducts, branchId: 'b-3'), isFalse);

    // Verify branch B works when active device is switched to b-2.
    await (db.update(db.devices)..where((d) => d.isActive.equals(true))).write(
      const DevicesCompanion(branchId: Value('b-2')),
    );
    expect(await auth.switchActiveUser(userId: multi.id, pin: '4729'), isTrue);
    await authorizer.requireCapability(
      AppCapability.manageProducts,
      merchantId: merchant.id,
      branchId: 'b-2',
    );

    // Revoke branch B membership and verify denial immediately.
    await (db.update(db.devices)..where((d) => d.isActive.equals(true))).write(
      DevicesCompanion(branchId: Value(branchA.id)),
    );
    await signInOwner();
    await staffRepo.setBranchMemberships(userId: multi.id, branchIds: [branchA.id]);
    expect(await staffRepo.getBranchMemberships(multi.id), equals([branchA.id]));
    await (db.update(db.devices)..where((d) => d.isActive.equals(true))).write(
      const DevicesCompanion(branchId: Value('b-2')),
    );
    expect(await auth.switchActiveUser(userId: multi.id, pin: '4729'), isFalse);

    // Clearing memberships sets users.branch_id to null (no implicit all-branch grant).
    await (db.update(db.devices)..where((d) => d.isActive.equals(true))).write(
      DevicesCompanion(branchId: Value(branchA.id)),
    );
    await signInOwner();
    await staffRepo.setBranchMemberships(userId: multi.id, branchIds: const []);
    final row = await (db.select(db.users)..where((u) => u.id.equals(multi.id))).getSingle();
    expect(row.branchId, isNull);
    expect(await auth.switchActiveUser(userId: multi.id, pin: '4729'), isFalse);
  });

  test('temporary PIN blocks capabilities and posting until rotated without reuse', () async {
    await signInOwner();
    final staffRepo = getIt<StaffRepository>();
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    final posting = getIt<LocalPostingAuthorizer>();

    final tempUser = await staffRepo.createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Temp Cashier',
      role: UserRole.cashier,
      pin: '3918',
      isTemporaryPin: true,
    );
    expect(tempUser.mustChangePin, isTrue);
    expect(await auth.switchActiveUser(userId: tempUser.id, pin: '3918'), isTrue);
    expect(authorizer.canAccess(AppCapability.viewProducts, branchId: branchA.id), isFalse);
    await expectLater(
      authorizer.requireCapability(
        AppCapability.createSale,
        merchantId: merchant.id,
        branchId: branchA.id,
      ),
      throwsStateError,
    );
    await expectLater(
      posting.authorizeCheckout(
        merchantId: merchant.id,
        branchId: branchA.id,
        sessionId: auth.activeSession!.id,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('PIN المؤقت'),
        ),
      ),
    );

    // Reject reusing the temporary PIN.
    await expectLater(
      staffRepo.changeOwnPin(
        userId: tempUser.id,
        currentPin: '3918',
        newPin: '3918',
      ),
      throwsArgumentError,
    );

    // Rotating to a new PIN clears mustChangePin and writes audit entry.
    await staffRepo.changeOwnPin(
      userId: tempUser.id,
      currentPin: '3918',
      newPin: '9462',
    );
    final updatedRow = await (db.select(db.users)..where((u) => u.id.equals(tempUser.id))).getSingle();
    expect(updatedRow.mustChangePin, isFalse);
    expect(updatedRow.pinUpdatedAt, isNotNull);
    final audit = await (db.select(db.auditLogs)
          ..where((a) => a.entityId.equals(tempUser.id) & a.action.equals('staff.pin_changed')))
        .get();
    expect(audit, isNotEmpty);

    expect(await auth.switchActiveUser(userId: tempUser.id, pin: '9462'), isTrue);
    expect(authorizer.canAccess(AppCapability.createSale, branchId: branchA.id), isTrue);
  });

  test('per-employee policy override supersedes role defaults and Solo Owner rule holds', () async {
    await signInOwner();
    final staffRepo = getIt<StaffRepository>();
    final policyRepo = getIt<PolicyRepository>();
    final approvals = getIt<ApprovalService>();

    final ownerProfile = (await staffRepo.getStaffById(ownerId))!;
    final cashier = await staffRepo.createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Trusted Cashier',
      role: UserRole.cashier,
      pin: '5182',
    );
    await policyRepo.saveStaffPolicyOverride(
      merchantId: merchant.id,
      userId: cashier.id,
      maxDiscountPercent: 25,
      canEditPrice: true,
    );

    final effective = await policyRepo.getEffectivePolicyForUser(
      merchantId: merchant.id,
      userId: cashier.id,
      role: UserRole.cashier,
    );
    expect(effective.maxDiscountPercent, 25);
    expect(effective.canEditPrice, isTrue);

    final cashierEval = await approvals.evaluate(
      activeUser: cashier,
      action: const ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'Discount 20%',
        requestedPercent: 20,
      ),
    );
    expect(cashierEval, isA<ApprovalAllowed>());

    final ownerEval = await approvals.evaluate(
      activeUser: ownerProfile,
      action: const ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-2',
        targetEntityDescription: 'Discount 90%',
        requestedPercent: 90,
      ),
    );
    expect(ownerEval, isA<ApprovalAllowed>());

    final regularCashier = await staffRepo.createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Regular Cashier',
      role: UserRole.cashier,
      pin: '6391',
    );
    final regularEval = await approvals.evaluate(
      activeUser: regularCashier,
      action: const ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-3',
        targetEntityDescription: 'Discount 20%',
        requestedPercent: 20,
      ),
    );
    expect(regularEval, isA<ApprovalRequired>());
  });

  testWidgets('reports screen hides export and profit tab for viewer and denies locked state', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var exported = false;
    final destination = ExportDestination.forTesting((name, mime, bytes) async {
      exported = true;
      return ExportResult.saved;
    });

    // Locked state blocks reports content and export button.
    await tester.pumpWidget(MaterialApp(
      home: ReportsDashboardScreen(exportDestination: destination),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reports-access-restricted')), findsOneWidget);
    expect(find.byKey(const Key('reports-export-button')), findsNothing);
    expect(exported, isFalse);

    // Viewer can view daily closing but cannot see profit tab or export button.
    await signInOwner();
    final viewer = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'Audit Viewer',
      role: UserRole.viewer,
      pin: '7528',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: viewer.id, pin: '7528'),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('إقفال اليومية'), findsOneWidget);
    expect(find.text('الأرباح والخسائر'), findsNothing);
    expect(find.byKey(const Key('reports-export-button')), findsNothing);
    expect(exported, isFalse);

    // Owner sees Profit & Loss tab and export button.
    await signInOwner();
    await tester.pumpAndSettle();
    expect(find.text('الأرباح والخسائر'), findsOneWidget);
    expect(find.byKey(const Key('reports-export-button')), findsOneWidget);
  });
}
