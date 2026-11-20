import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/domain/models/checkout_approval_required.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  Future<void> seedCustomer() => db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: 'customer',
          merchantId: 'merchant',
          branchId: const Value('branch'),
          name: 'Customer',
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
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
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'device',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            deviceName: 'Register',
            platform: 'windows',
          ),
        );
    await seedCustomer();
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'unit',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Unit',
            symbol: 'u',
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: 'product',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Product',
            baseUnitId: 'unit',
            defaultSellingPrice: 2000,
            purchaseCost: 1000,
            trackStock: const Value(false),
          ),
        );
  });

  tearDown(() async {
    await getIt.reset();
    await db.close();
  });

  Future<String> post({
    String? actorId,
    String? deviceId,
    String branchId = 'branch',
    int discount = 0,
    int priceCut = 0,
    String? approvalId,
    String? notes,
    String id = 'sale',
  }) {
    final now = DateTime(2026, 11, 20);
    final subtotal = Money(2000 - priceCut);
    final total = Money(2000 - priceCut - discount);
    return getIt<SaleRepository>().checkoutSale(
      sale: SaleInvoice(
        id: id,
        merchantId: 'merchant',
        branchId: branchId,
        invoiceNumber: 'INV-1',
        customerId: 'customer',
        cashierId: actorId,
        deviceId: deviceId,
        subtotal: subtotal,
        discountAmount: Money(discount),
        taxAmount: const Money(0),
        totalAmount: total,
        paidAmount: const Money(0),
        remainingAmount: total,
        paymentStatus: PaymentStatus.unpaid,
        createdAt: now,
        updatedAt: now,
        notes: notes,
      ),
      items: [
        SaleItem(
          id: 'line-$id',
          saleId: id,
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          unitName: 'Unit',
          quantity: const Quantity(1),
          unitPrice: subtotal,
          totalPrice: subtotal,
          createdAt: now,
        ),
      ],
      payments: [],
      approvalId: approvalId,
    );
  }

  Future<String> createStaff(
    UserRole role, {
    String branchId = 'branch',
    String pin = '2481',
  }) async {
    final user =
        await StaffRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
        ).createStaffMember(
          merchantId: 'merchant',
          branchId: branchId,
          name: role.name,
          role: role,
          pin: pin,
        );
    return user.id;
  }

  Future<void> enter(String id, {String pin = '2481'}) async {
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: id, pin: pin),
      isTrue,
    );
  }

  Future<CheckoutApprovalRequired> reviewFor({
    int discount = 180,
    int priceCut = 0,
  }) async {
    try {
      await post(discount: discount, priceCut: priceCut);
      throw TestFailure('Expected an approval prompt');
    } on CheckoutApprovalRequired catch (review) {
      return review;
    }
  }

  Future<String> approve(
    CheckoutApprovalRequired review, {
    String pin = '9062',
    String? reason,
  }) =>
      getIt<LocalPostingApprovals>().approve(review, pin: pin, reason: reason);

  test(
    'checkout requires an authenticated staff session inside the repository',
    () async {
      await expectLater(post(), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'cashier cannot post a discount above policy without approval',
    () async {
      await enter(await createStaff(UserRole.cashier));
      await expectLater(post(discount: 180), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'approval binds the exact sale, actor, payload and a single posting',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final manager = await createStaff(UserRole.manager, pin: '9062');
      await enter(cashier);
      final review = await reviewFor();
      expect(review.requiredRole, UserRole.manager);
      final id = await approve(review);
      expect(getIt<StaffAuthService>().activeSession?.userId, cashier);

      await expectLater(
        post(discount: 180, notes: 'changed', approvalId: id),
        throwsStateError,
      );
      await expectLater(post(discount: 181, approvalId: id), throwsStateError);
      await expectLater(
        post(discount: 180, id: 'different-sale', approvalId: id),
        throwsStateError,
      );
      expect(await db.select(db.sales).get(), isEmpty);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );

      expect(await post(discount: 180, approvalId: id), 'sale');
      expect(await post(discount: 180, approvalId: id), 'sale');
      expect(await db.select(db.sales).get(), hasLength(1));
      expect(await db.select(db.syncOutbox).get(), hasLength(1));
      final grant = await db.select(db.postingApprovals).getSingle();
      expect(grant.consumedTransactionId, 'sale');
      expect(grant.approverId, manager);
      expect((await db.select(db.approvalRequests).getSingle()).id, id);
    },
  );

  test('lowering a catalog price cannot bypass the discount cap', () async {
    await enter(await createStaff(UserRole.cashier));
    expect(
      (await reviewFor(discount: 0, priceCut: 220)).requiredRole,
      UserRole.owner,
    );
    expect(await db.select(db.sales).get(), isEmpty);
  });

  test(
    'switching back to the same cashier invalidates an unused approval',
    () async {
      await createStaff(UserRole.manager, pin: '9062');
      final cashier = await createStaff(UserRole.cashier);
      await enter(cashier);
      final id = await approve(await reviewFor());
      final session = getIt<StaffAuthService>().activeSession!.id;

      getIt<StaffAuthService>().lockSession();
      await enter(cashier);
      expect(getIt<StaffAuthService>().activeSession!.id, isNot(session));
      await expectLater(post(discount: 180, approvalId: id), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );
    },
  );

  test('only the current owner can restore a backup and it excludes unused approvals', () async {
    final owner = await createStaff(UserRole.owner, pin: '1506');
    await createStaff(UserRole.manager, pin: '9062');
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final id = await approve(await reviewFor());

    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    expect(backup.data, isNot(contains('postingApprovals')));
    final restore = getIt<BackupDeserializer>().restore;
    await expectLater(
      restore(backup, forceMerchantOverride: true),
      throwsStateError,
    );
    getIt<StaffAuthService>().lockSession();
    await expectLater(restore(backup), throwsStateError);
    expect((await db.select(db.postingApprovals).getSingle()).id, id);
    await enter(owner, pin: '1506');
    await restore(backup);

    expect(await db.select(db.postingApprovals).get(), isEmpty);
    expect((await db.select(db.approvalRequests).getSingle()).id, id);
    await enter(cashier);
    await expectLater(post(discount: 180, approvalId: id), throwsStateError);
    expect(await db.select(db.sales).get(), isEmpty);
  });

  test('expired and revised policy approvals leave no postings', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final id = await approve(await reviewFor());
    await (db.update(
      db.postingApprovals,
    )..where((grant) => grant.id.equals(id))).write(
      PostingApprovalsCompanion(
        expiresAtMillis: Value(DateTime.now().millisecondsSinceEpoch - 1),
      ),
    );
    await expectLater(post(discount: 180, approvalId: id), throwsStateError);

    final policies = getIt<PolicyRepository>();
    final policy = await policies.getPolicyForRole(
      merchantId: 'merchant',
      role: UserRole.cashier,
    );
    await policies.savePolicy(policy);
    final unexpired = await approve(await reviewFor());
    // Saving identical values still advances the policy revision.
    await policies.savePolicy(policy);
    await expectLater(
      post(discount: 180, approvalId: unexpired),
      throwsStateError,
    );
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test(
    'a failed sale rolls back approval consumption, allowing a retry',
    () async {
      await createStaff(UserRole.manager, pin: '9062');
      await enter(await createStaff(UserRole.cashier));
      final id = await approve(await reviewFor());
      await db.delete(db.customers).go();
      await expectLater(post(discount: 180, approvalId: id), throwsStateError);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await seedCustomer();
      expect(await post(discount: 180, approvalId: id), 'sale');
    },
  );

  test('manager limit and emergency reason are enforced inside the approval service', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final ownerReview = await reviewFor(discount: 220);
    expect(ownerReview.requiredRole, UserRole.owner);
    await expectLater(approve(ownerReview), throwsStateError);

    final policies = getIt<PolicyRepository>();
    final managerPolicy = await policies.getPolicyForRole(
      merchantId: 'merchant',
      role: UserRole.manager,
    );
    await policies.savePolicy(
      managerPolicy.copyWith(emergencyManagerCapPercent: 12),
    );
    final emergency = await reviewFor(discount: 220);
    expect(emergency.emergency, isTrue);
    await expectLater(approve(emergency), throwsStateError);
    final id = await approve(emergency, reason: 'Customer service');
    expect(await post(discount: 220, approvalId: id), 'sale');
    expect(
      (await db.select(db.approvalRequests).getSingle()).status,
      'emergencyOverride',
    );
    final sync = await db.select(db.syncOutbox).get();
    expect(
      sync.map((event) => event.entityType),
      containsAll(['approval_request', 'sale']),
    );
  });

  test(
    'a Viewer and a cashier without the correct branch cannot post a sale',
    () async {
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'other',
              merchantId: 'merchant',
              branchCode: 'O',
              name: 'Other branch',
            ),
          );
      await enter(await createStaff(UserRole.viewer));
      await expectLater(post(), throwsStateError);
      await enter(await createStaff(UserRole.cashier));
      await expectLater(post(branchId: 'other'), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
    },
  );

  test('checkout attaches the verified worker and device, including after rejected identity mismatches', () async {
    final id = await createStaff(UserRole.cashier);
    await enter(id);
    final auth = getIt<StaffAuthService>();
    final previousSession = auth.activeSession!.id;
    await expectLater(post(actorId: 'other-staff'), throwsStateError);
    await expectLater(post(deviceId: 'other-device'), throwsStateError);
    auth.lockSession();
    await expectLater(post(), throwsStateError);
    expect(await auth.unlockSession('2481'), isTrue);
    expect(auth.activeSession!.id, isNot(previousSession));
    expect(await post(), 'sale');
    final sale = await db.select(db.sales).getSingle();
    expect(sale.cashierId, id);
    expect(sale.deviceId, 'device');
  });

  test(
    'locking during a gateway write rolls back the document and outbox',
    () async {
      await enter(await createStaff(UserRole.cashier));
      final started = Completer<void>();
      final resume = Completer<void>();
      final result = getIt<PostingGateway>().post(
        const PostingRequest(
          transactionId: 'txn',
          action: saleCheckoutAction,
          payloadHash: 'synthetic',
          checkoutTerms: CheckoutApprovalTerms(
            documentRevision: '1',
            amountMinor: 0,
            currency: 'EGP',
            catalogGrossMinor: 0,
            discountMinor: 0,
          ),
        ),
        (context) async {
          await context.allocateDocumentNumber(
            documentType: 'sale',
            documentId: 'invoice',
          );
          started.complete();
          await resume.future;
          return const PostingCommit(effects: {});
        },
      );
      final rejected = expectLater(result, throwsStateError);
      await started.future.timeout(const Duration(seconds: 5));
      getIt<StaffAuthService>().lockSession();
      resume.complete();
      await rejected;
      expect(await db.select(db.issuedDocumentNumbers).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'manager PIN review is scoped and preserves the cashier session',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final manager = await createStaff(UserRole.manager, pin: '9062');
      await enter(cashier);
      final auth = getIt<StaffAuthService>();
      final current = auth.activeSession;
      expect(
        (await auth.verifyOverridePin(merchantId: 'merchant', pin: '9062'))?.id,
        manager,
      );
      expect(auth.activeSession, same(current));
      expect(auth.activeUser?.id, cashier);

      await createStaff(UserRole.owner, pin: '9062');
      expect(
        await auth.verifyOverridePin(merchantId: 'merchant', pin: '9062'),
        isNull,
      );
      expect(auth.activeSession, same(current));
    },
  );

  test(
    'staff PIN changes require an unlocked owner from the same branch',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final owner = await createStaff(UserRole.owner, pin: '1506');
      final staff = getIt<StaffRepository>();
      await expectLater(
        staff.setStaffPin(id: cashier, newPin: '3031'),
        throwsStateError,
      );
      await enter(cashier);
      await expectLater(
        staff.setStaffPin(id: cashier, newPin: '3031'),
        throwsStateError,
      );
      await enter(owner, pin: '1506');
      await staff.setStaffPin(id: cashier, newPin: '3031');
      expect(await staff.verifyStaffPin(id: cashier, pin: '3031'), isTrue);
    },
  );
}
