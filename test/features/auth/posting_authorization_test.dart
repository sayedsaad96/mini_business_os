import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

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
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: 'customer',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Customer',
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
  }) {
    final now = DateTime(2026, 11, 20);
    return getIt<SaleRepository>().checkoutSale(
      sale: SaleInvoice(
        id: 'sale',
        merchantId: 'merchant',
        branchId: branchId,
        invoiceNumber: 'INV-1',
        customerId: 'customer',
        cashierId: actorId,
        deviceId: deviceId,
        subtotal: const Money(2000),
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: const Money(2000),
        paidAmount: const Money(0),
        remainingAmount: const Money(2000),
        paymentStatus: PaymentStatus.unpaid,
        createdAt: now,
        updatedAt: now,
      ),
      items: [],
      payments: [],
    );
  }

  Future<String> createStaff(
    UserRole role, {
    String branchId = 'branch',
    String pin = '2481',
  }) async {
    final user = await StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db)).createStaffMember(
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
