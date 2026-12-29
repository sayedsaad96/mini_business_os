import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/database/money_account_ledger.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/owner/data/repositories/owner_remote_repository_impl.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/domain/services/owner_cloud_client.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:uuid/uuid.dart';

import '../../support/mock_cloud_sync_client.dart';
import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late StaffAuthServiceImpl staffAuthService;
  late SyncRepositoryImpl syncRepo;
  late OwnerRemoteRepositoryImpl repository;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final branch1Id = uuid.v4();
  final branch2Id = uuid.v4();
  late String ownerId;
  final cashier1Id = uuid.v4();
  final customer1Id = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final staffRepo = StaffRepositoryImpl(
      db,
      credentials: testStaffPinCredentials(db),
    );
    staffAuthService = StaffAuthServiceImpl(
      staffRepo,
      ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)),
    );
    final cloudClient = MockCloudSyncClient();
    final connectivity = ConnectivityService(autoStart: false);
    syncRepo = SyncRepositoryImpl(db, cloudClient, connectivity);

    repository = OwnerRemoteRepositoryImpl(
      db: db,
      staffAuth: staffAuthService,
      syncRepo: syncRepo,
      reports: ReportRepositoryImpl(db),
    );

    // Seed Merchant & Branches
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: merchantId,
            businessName: 'متاجر الأمل',
            merchantCode: 'MER-001',
            businessPreset: 'clothing',
          ),
        );

    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branch1Id,
            merchantId: merchantId,
            name: 'فرع المعادي',
            branchCode: 'B-01',
          ),
        );

    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branch2Id,
            merchantId: merchantId,
            name: 'فرع مدينة نصر',
            branchCode: 'B-02',
          ),
        );

    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'owner-test-device',
            merchantId: merchantId,
            branchId: Value(branch1Id),
            deviceName: 'Test register',
            platform: 'test',
          ),
        );
    final owner = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branch1Id,
      name: 'الحاج إبراهيم (المالك)',
      role: UserRole.owner,
      pin: '1234',
    );
    ownerId = owner.id;
    expect(
      await staffAuthService.switchActiveUser(userId: owner.id, pin: '1234'),
      isTrue,
    );

    // Seed Cashier
    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: cashier1Id,
            merchantId: merchantId,
            branchId: Value(branch1Id),
            name: 'أحمد الكاشير',
            role: 'cashier',
            pinHash: 'dummy',
            isActive: const Value(true),
          ),
        );

    // Seed Customer with debt ("ليا")
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: customer1Id,
            merchantId: merchantId,
            name: 'عميل آجل 1',
            currentBalance: const Value(150000), // 1,500.00 EGP
          ),
        );

    // Seed Supplier with debt ("عليا")
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: uuid.v4(),
            merchantId: merchantId,
            name: 'مورد البضاعة 1',
            currentBalance: const Value(200000), // 2,000.00 EGP
          ),
        );

    // Seed Completed Sales Today (Branch 1: 5,000, Branch 2: 3,000)
    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: uuid.v4(),
            merchantId: merchantId,
            branchId: branch1Id,
            customerId: customer1Id,
            cashierId: Value(cashier1Id),
            invoiceNumber: 'INV-001',
            subtotal: 500000,
            totalAmount: 500000, // 5,000.00 EGP
            status: const Value('completed'),
          ),
        );

    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: uuid.v4(),
            merchantId: merchantId,
            branchId: branch2Id,
            customerId: customer1Id,
            cashierId: Value(cashier1Id),
            invoiceNumber: 'INV-002',
            subtotal: 300000,
            totalAmount: 300000, // 3,000.00 EGP
            status: const Value('completed'),
          ),
        );

    // Seed Open Shift on Branch 1 with starting cash 1,000.00 EGP
    await db
        .into(db.cashShifts)
        .insert(
          CashShiftsCompanion.insert(
            id: uuid.v4(),
            merchantId: merchantId,
            branchId: branch1Id,
            userId: Value(cashier1Id),
            shiftNumber: 1,
            openingCash: 100000,
            openedAt: DateTime.now(),
            status: const Value('open'),
          ),
        );
  });

  tearDown(() async {
    staffAuthService.dispose();
    await db.close();
  });

  Future<String> seedRequest({
    String? forMerchant,
    String? forBranch,
    String requestedValue = '100',
  }) async {
    final id = uuid.v4();
    await db
        .into(db.approvalRequests)
        .insert(
          ApprovalRequestsCompanion.insert(
            id: id,
            merchantId: forMerchant ?? merchantId,
            branchId: forBranch ?? branch1Id,
            requestedByUserId: cashier1Id,
            actionType: 'discount',
            targetEntityId: 'sale-$id',
            targetEntityDescription: 'طلب خصم',
            requestedValue: requestedValue,
            policyLimit: '100',
            status: 'pending',
          ),
        );
    return id;
  }

  group('OwnerRemoteRepositoryImpl Tests', () {
    test(
      'competing decisions preserve the first outcome and enqueue once',
      () async {
        final id = await seedRequest();
        final results = await Future.wait([
          repository
              .approveDecision(merchantId: merchantId, decisionId: id)
              .then((_) => true, onError: (Object _) => false),
          repository
              .rejectDecision(
                merchantId: merchantId,
                decisionId: id,

                reason: 'راجع السعر',
              )
              .then((_) => true, onError: (Object _) => false),
        ]);
        expect(results.where((result) => result), hasLength(1));
        final request = await db.select(db.approvalRequests).getSingle();
        final event = await db.select(db.syncOutbox).getSingle();
        expect(event.payload, contains(request.status));
        expect(request.approvedByUserId, ownerId);
        expect(await db.select(db.postingApprovals).get(), isEmpty);
      },
    );

    test('an owner cannot decide for another branch or merchant', () async {
      final otherBranch = await seedRequest(forBranch: branch2Id);
      const anotherMerchant = 'another-merchant';
      final otherTenant = await seedRequest(forMerchant: anotherMerchant);
      for (final id in [otherBranch, otherTenant]) {
        await expectLater(
          repository.approveDecision(merchantId: merchantId, decisionId: id),
          throwsStateError,
        );
      }
      await expectLater(
        repository.rejectDecision(
          merchantId: anotherMerchant,
          decisionId: otherTenant,

          reason: 'راجع السعر',
        ),
        throwsStateError,
      );
      expect(
        (await db.select(db.approvalRequests).get()).map((row) => row.status),
        everyElement('pending'),
      );
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('a locked or deactivated owner cannot record a decision', () async {
      final id = await seedRequest();
      staffAuthService.lockSession();
      await expectLater(
        repository.rejectDecision(
          merchantId: merchantId,
          decisionId: id,

          reason: 'راجع السعر',
        ),
        throwsStateError,
      );
      expect(await staffAuthService.unlockSession('1234'), isTrue);
      await db
          .update(db.devices)
          .write(const DevicesCompanion(isActive: Value(false)));
      await expectLater(
        repository.approveDecision(merchantId: merchantId, decisionId: id),
        throwsStateError,
      );
      await db
          .update(db.devices)
          .write(const DevicesCompanion(isActive: Value(true)));
      await (db.update(db.users)..where((row) => row.id.equals(ownerId))).write(
        const UsersCompanion(isActive: Value(false)),
      );
      await expectLater(
        repository.approveDecision(merchantId: merchantId, decisionId: id),
        throwsStateError,
      );
      expect(
        (await db.select(db.approvalRequests).getSingle()).status,
        'pending',
      );
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test(
      'a sensitive persisted request cannot be approved without a PIN',
      () async {
        final id = await seedRequest(requestedValue: '25000');
        await expectLater(
          repository.approveDecision(merchantId: merchantId, decisionId: id),
          throwsStateError,
        );
        expect(
          (await db.select(db.approvalRequests).getSingle()).status,
          'pending',
        );
      },
    );

    test('pulse only reports confirmed collections and reacts to expense and shift changes', () async {
      final updates = StreamIterator(
        repository.watchPulseMetrics(merchantId, branchId: branch1Id),
      );
      addTearDown(updates.cancel);
      expect(await updates.moveNext(), isTrue);
      expect(updates.current.totalCollectionsToday, 0);
      expect(updates.current.totalExpensesToday, 0);
      expect(updates.current.freshness.lastSyncedAt, isNull);

      final expensesChanged = updates.moveNext();
      await db
          .into(db.moneyAccounts)
          .insert(
            MoneyAccountsCompanion.insert(
              id: 'owner-pulse-cash',
              merchantId: merchantId,
              branchId: Value(branch1Id),
              name: 'خزينة الاختبار',
              type: 'cash',
            ),
          );
      await db
          .into(db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: 'owner-pulse-expense',
              merchantId: merchantId,
              branchId: branch1Id,
              moneyAccountId: 'owner-pulse-cash',
              categoryId: 'rent',
              categoryName: 'إيجار',
              amount: 7070,
              expenseDate: DateTime.now(),
            ),
          );
      expect(await expensesChanged.timeout(const Duration(seconds: 3)), isTrue);
      while (updates.current.totalExpensesToday == 0) {
        expect(
          await updates.moveNext().timeout(const Duration(seconds: 3)),
          isTrue,
        );
      }
      expect(updates.current.totalExpensesToday, 7070);

      final collectionsChanged = updates.moveNext();
      await MoneyAccountLedger(db).post(
        merchantId: merchantId,
        branchId: branch1Id,
        accountId: 'owner-pulse-cash',
        transactionId: 'owner-pulse-receipt',
        kind: 'customer_receipt',
        signedAmount: 3020,
        effectiveAt: DateTime.now(),
      );
      expect(
        await collectionsChanged.timeout(const Duration(seconds: 3)),
        isTrue,
      );
      expect(updates.current.totalCollectionsToday, 3020);

      final shiftChanged = updates.moveNext();
      await (db.update(db.cashShifts)
            ..where((row) => row.branchId.equals(branch1Id)))
          .write(const CashShiftsCompanion(status: Value('closed')));
      expect(await shiftChanged.timeout(const Duration(seconds: 3)), isTrue);
      while (updates.current.branchSummaries
          .singleWhere((branch) => branch.branchId == branch1Id)
          .hasActiveShift) {
        expect(
          await updates.moveNext().timeout(const Duration(seconds: 3)),
          isTrue,
        );
      }
      expect(updates.current.totalCashInDrawers, 0);
    });

    test('getPulseMetrics returns aggregated multi-branch metrics and branch summaries', () async {
      final pulse = await repository.getPulseMetrics(merchantId);

      // Total Sales: 5,000 + 3,000 = 8,000.00 EGP (800,000 minor units)
      expect(pulse.totalSalesToday, equals(800000));
      expect(pulse.salesCountToday, equals(2));
      expect(pulse.totalReceivables, equals(150000));
      expect(pulse.totalPayables, equals(200000));
      expect(pulse.totalCashInDrawers, equals(100000));
      expect(pulse.branchSummaries.length, equals(2));

      final branch1 = pulse.branchSummaries.firstWhere(
        (b) => b.branchId == branch1Id,
      );
      expect(branch1.salesToday, equals(500000));
      expect(branch1.hasActiveShift, isTrue);
      expect(branch1.activeCashierName, equals('أحمد الكاشير'));

      final branch2 = pulse.branchSummaries.firstWhere(
        (b) => b.branchId == branch2Id,
      );
      expect(branch2.salesToday, equals(300000));
      expect(branch2.hasActiveShift, isFalse);
    });

    test('getPulseMetrics filters by branchId when specified', () async {
      final branch1Pulse = await repository.getPulseMetrics(
        merchantId,
        branchId: branch1Id,
      );

      expect(branch1Pulse.totalSalesToday, equals(500000));
      expect(branch1Pulse.salesCountToday, equals(1));
    });

    test(
      'getPendingDecisions loads pending items and maps sensitivity',
      () async {
        final req1Id = uuid.v4();
        final req2Id = uuid.v4();

        // Routine discount: 100.00 EGP (10,000 minor units <= 20,000)
        await db
            .into(db.approvalRequests)
            .insert(
              ApprovalRequestsCompanion.insert(
                id: req1Id,
                merchantId: merchantId,
                branchId: branch1Id,
                requestedByUserId: cashier1Id,
                actionType: 'discount',
                targetEntityId: 'sale-01',
                targetEntityDescription: 'خصم ترويجي 100 ج.م',
                requestedValue: '10000',
                policyLimit: '0',
                status: 'pending',
                createdAt: Value(DateTime.now()),
              ),
            );

        // Sensitive high credit: 4,000.00 EGP (400,000 minor units > 300,000)
        await db
            .into(db.approvalRequests)
            .insert(
              ApprovalRequestsCompanion.insert(
                id: req2Id,
                merchantId: merchantId,
                branchId: branch1Id,
                requestedByUserId: cashier1Id,
                actionType: 'credit_limit',
                targetEntityId: 'customer-01',
                targetEntityDescription: 'بيع آجل فوق الحد بمقدار 4,000 ج.م',
                requestedValue: '400000',
                policyLimit: '50000',
                status: 'pending',
                createdAt: Value(DateTime.now()),
              ),
            );

        final decisions = await repository.getPendingDecisions(merchantId);
        expect(decisions.length, equals(2));

        final routine = decisions.firstWhere((d) => d.id == req1Id);
        expect(routine.category, equals(DecisionCategory.discountOverride));
        expect(routine.isSensitive, isFalse);

        final sensitive = decisions.firstWhere((d) => d.id == req2Id);
        expect(
          sensitive.category,
          equals(DecisionCategory.creditLimitOverride),
        );
        expect(sensitive.isSensitive, isTrue);
      },
    );

    test('approveDecision atomically updates request, creates audit, and enqueues sync event', () async {
      final reqId = uuid.v4();
      await db
          .into(db.approvalRequests)
          .insert(
            ApprovalRequestsCompanion.insert(
              id: reqId,
              merchantId: merchantId,
              branchId: branch1Id,
              requestedByUserId: cashier1Id,
              actionType: 'discount',
              targetEntityId: 'sale-02',
              targetEntityDescription: 'خصم معتمد',
              requestedValue: '5000',
              policyLimit: '0',
              status: 'pending',
              createdAt: Value(DateTime.now()),
            ),
          );

      await repository.approveDecision(
        merchantId: merchantId,
        decisionId: reqId,

        note: 'موافق مع الخصم',
      );

      // 1. Verify approval request updated
      final updatedReq = await (db.select(
        db.approvalRequests,
      )..where((tbl) => tbl.id.equals(reqId))).getSingle();
      expect(updatedReq.status, equals('approved'));
      expect(updatedReq.approvedByUserId, equals(ownerId));
      expect(updatedReq.reason, equals('موافق مع الخصم'));
      expect(updatedReq.resolvedAt, isNotNull);

      // 2. Verify sync_outbox event enqueued
      final outboxEvents = await syncRepo.watchOutboxEvents(merchantId).first;
      expect(outboxEvents.length, equals(1));
      final event = outboxEvents.first;
      expect(event.entityType, equals('decision_resolution'));
      expect(event.entityId, equals(reqId));
      expect(event.operation, equals('insert'));

      expect(event.payload['status'], equals('approved'));
      expect(event.payload['reviewerId'], equals(ownerId));
    });

    test('rejectDecision atomically updates request to rejected and enqueues sync event', () async {
      final reqId = uuid.v4();
      await db
          .into(db.approvalRequests)
          .insert(
            ApprovalRequestsCompanion.insert(
              id: reqId,
              merchantId: merchantId,
              branchId: branch1Id,
              requestedByUserId: cashier1Id,
              actionType: 'expense',
              targetEntityId: 'exp-01',
              targetEntityDescription: 'مصروف غير مبرر',
              requestedValue: '150000',
              policyLimit: '50000',
              status: 'pending',
              createdAt: Value(DateTime.now()),
            ),
          );

      await repository.rejectDecision(
        merchantId: merchantId,
        decisionId: reqId,

        reason: 'المبلغ غير معتمد هذا الشهر',
      );

      final updatedReq = await (db.select(
        db.approvalRequests,
      )..where((tbl) => tbl.id.equals(reqId))).getSingle();
      expect(updatedReq.status, equals('rejected'));
      expect(updatedReq.reason, equals('المبلغ غير معتمد هذا الشهر'));

      final outboxEvents = await syncRepo.watchOutboxEvents(merchantId).first;
      final event = outboxEvents.first;
      expect(event.payload['status'], equals('rejected'));
      expect(event.payload['reason'], equals('المبلغ غير معتمد هذا الشهر'));
    });

    test('a sensitive request records the authenticated owner after PIN confirmation', () async {
      final id = await seedRequest(requestedValue: '25000');
      await expectLater(
        repository.approveDecision(
          merchantId: merchantId,
          decisionId: id,
          pin: '9999',
        ),
        throwsStateError,
      );
      await repository.approveDecision(
        merchantId: merchantId,
        decisionId: id,
        pin: '1234',
      );
      final request = await db.select(db.approvalRequests).getSingle();
      expect(request.status, 'approved');
      expect(request.approvedByUserId, ownerId);
      expect(await db.select(db.postingApprovals).get(), isEmpty);
    });

    test(
      'remote-only branches without totals never inherit local balances',
      () async {
        final now = DateTime.utc(2026, 12, 26);
        final remote = OwnerRemoteRepositoryImpl(
          db: db,
          staffAuth: staffAuthService,
          syncRepo: syncRepo,
          reports: ReportRepositoryImpl(db),
          cloudClient: _FakeOwnerCloudClient(
            OwnerCloudPulse.fromJson({
              'merchant_id': merchantId,
              'server_time': now.toIso8601String(),
              'branches': [
                {
                  'branch_id': 'remote-only',
                  'branch_name': 'Remote',
                  'last_sequence': 12,
                  'last_ack_at': now.toIso8601String(),
                },
              ],
            }),
          ),
        );
        final reads = await Future.wait([
          remote.getPulseMetrics(merchantId),
          remote.getPulseMetrics(merchantId),
        ]);
        final fake = remote.cloudClient as _FakeOwnerCloudClient;
        expect(fake.fetchCount, 1);
        final metrics = reads.first;
        final watched = await remote.watchPulseMetrics(merchantId).first;
        expect(watched.branchSummaries.single.branchId, 'remote-only');
        expect(fake.fetchCount, 2);
        expect(metrics.branchSummaries.single.branchId, 'remote-only');
        expect(metrics.freshness.state, DataFreshnessState.incomplete);
        expect(metrics.totalReceivables, 0);
        await expectLater(
          remote.getPulseMetrics(merchantId, branchId: branch1Id),
          throwsStateError,
        );
      },
    );

    test('pulse computes real expected drawer cash excluding pending cheques and merges server freshness', () async {
      final now = DateTime.now();
      await (db.update(
        db.cashShifts,
      )..where((s) => s.branchId.equals(branch1Id))).write(
        CashShiftsCompanion(
          openedAt: Value(now.subtract(const Duration(minutes: 5))),
        ),
      );
      final duringShift = now.subtract(const Duration(minutes: 2));
      await db
          .into(db.moneyAccounts)
          .insert(
            MoneyAccountsCompanion.insert(
              id: 'cash-b1',
              merchantId: merchantId,
              branchId: Value(branch1Id),
              name: 'درج 1',
              type: 'cash',
              isDefault: const Value(true),
            ),
          );
      await db
          .into(db.moneyAccounts)
          .insert(
            MoneyAccountsCompanion.insert(
              id: 'bank-b1',
              merchantId: merchantId,
              branchId: Value(branch1Id),
              name: 'بنك 1',
              type: 'bank',
            ),
          );
      // Cash sale payment (+400), expense (-150), transfer out of drawer (-100),
      // and a pending bank cheque (+900) that must NOT enter expected drawer cash.
      await db
          .into(db.payments)
          .insert(
            PaymentsCompanion.insert(
              id: 'pay-cash-1',
              merchantId: merchantId,
              branchId: branch1Id,
              saleId: 'sale-cash-1',
              moneyAccountId: 'cash-b1',
              paymentMethod: 'cash',
              amount: 40000,
              createdAt: Value(duringShift),
            ),
          );
      await db
          .into(db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: 'exp-cash-1',
              merchantId: merchantId,
              branchId: branch1Id,
              moneyAccountId: 'cash-b1',
              categoryId: 'misc',
              categoryName: 'متنوع',
              amount: 15000,
              paymentMethod: const Value('cash'),
              expenseDate: duringShift,
            ),
          );
      await db
          .into(db.moneyTransfers)
          .insert(
            MoneyTransfersCompanion.insert(
              id: 'tr-1',
              merchantId: merchantId,
              branchId: branch1Id,
              fromAccountId: 'cash-b1',
              toAccountId: 'bank-b1',
              amount: 10000,
              createdAt: Value(duringShift),
            ),
          );
      await db
          .into(db.paymentCheques)
          .insert(
            PaymentChequesCompanion.insert(
              id: 'chq-pending',
              merchantId: merchantId,
              branchId: branch1Id,
              partyType: 'customer',
              partyId: customer1Id,
              accountId: 'bank-b1',
              currency: 'EGP',
              amount: 90000,
              chequeNumber: 'CHK-1',
              requestHash: 'rh-1',
              status: 'pending',
              registeredAt: duringShift,
            ),
          );

      final serverTime = DateTime.utc(2026, 12, 25, 12);
      expect(
        (await repository.getPulseMetrics(merchantId)).totalCashInDrawers,
        115000,
      );
      final fakeCloud = _FakeOwnerCloudClient(
        OwnerCloudPulse(
          merchantId: merchantId,
          serverTime: serverTime,
          branches: [
            OwnerCloudBranchFreshness(
              branchId: branch1Id,
              branchName: 'فرع المعادي',
              businessTimeZone: 'Africa/Cairo',
              lastAckAt: serverTime.subtract(const Duration(minutes: 2)),
              publishedAt: serverTime.subtract(const Duration(minutes: 2)),
              totals: const {
                'sales': 2300,
                'count': 1,
                'collections': 100,
                'cash': 2300,
                'expenses': 30,
                'payables': 62,
                'receivables': 40,
                'shifts': 1,
              },
              lastSequence: 12,
              pendingApprovalsCount: 1,
              serverTime: serverTime,
            ),
            OwnerCloudBranchFreshness(
              branchId: branch2Id,
              branchName: 'فرع مدينة نصر',
              businessTimeZone: 'Africa/Cairo',
              lastAckAt: serverTime.subtract(const Duration(minutes: 45)),
              publishedAt: serverTime.subtract(const Duration(minutes: 45)),
              totals: const {
                'sales': 4500,
                'count': 1,
                'collections': 100,
                'cash': 4500,
                'expenses': 30,
                'payables': 62,
                'receivables': 40,
                'shifts': 1,
              },
              lastSequence: 4,
              pendingApprovalsCount: 0,
              serverTime: serverTime,
            ),
          ],
        ),
      );
      final cloudRepo = OwnerRemoteRepositoryImpl(
        db: db,
        staffAuth: staffAuthService,
        syncRepo: syncRepo,
        reports: ReportRepositoryImpl(db),
        cloudClient: fakeCloud,
      );

      final metrics = await cloudRepo.getPulseMetrics(merchantId);
      // Opening 1000 + cash sale 400 - expense 150 - transfer 100 = 1150 EGP.
      expect(metrics.totalCashInDrawers, 6800);
      expect(metrics.totalSalesToday, 6800);
      expect(metrics.totalReceivables, 80);
      final selected = await cloudRepo.getPulseMetrics(
        merchantId,
        branchId: branch2Id,
      );
      expect(selected.totalCashInDrawers, 4500);
      expect(selected.branchSummaries, hasLength(2));
      expect(metrics.freshness.state, DataFreshnessState.stale);
      expect(metrics.hasStaleOrIncompleteBranches, isTrue);
      expect(metrics.staleBranchNames, ['فرع مدينة نصر']);
      final b1 = metrics.branchSummaries.firstWhere(
        (b) => b.branchId == branch1Id,
      );
      final b2 = metrics.branchSummaries.firstWhere(
        (b) => b.branchId == branch2Id,
      );
      expect(b1.expectedDrawerCash, 2300);
      expect(b1.freshness.state, DataFreshnessState.live);
      expect(b1.pendingApprovalsCount, 1);
      expect(b2.freshness.state, DataFreshnessState.stale);
    });
  });
}

class _FakeOwnerCloudClient implements OwnerCloudClient {
  _FakeOwnerCloudClient(this._pulse);
  final OwnerCloudPulse _pulse;

  @override
  bool get supportsOwnerDecisions => false;

  @override
  bool get supportsOwnerPulse => true;

  @override
  Future<OwnerCloudPulse?> fetchOwnerPulse({String? branchId}) async {
    fetchCount++;
    return _pulse;
  }

  int fetchCount = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
