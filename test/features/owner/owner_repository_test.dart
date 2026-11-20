import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/owner/data/repositories/owner_remote_repository_impl.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/data/services/mock_cloud_sync_client.dart';
import 'package:uuid/uuid.dart';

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
  final ownerId = uuid.v4();
  final cashier1Id = uuid.v4();
  final customer1Id = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final staffRepo = StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db));
    staffAuthService = StaffAuthServiceImpl(staffRepo, ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)));
    final cloudClient = MockCloudSyncClient();
    final connectivity = ConnectivityService(autoStart: false);
    syncRepo = SyncRepositoryImpl(db, cloudClient, connectivity);

    repository = OwnerRemoteRepositoryImpl(
      db: db,
      staffAuth: staffAuthService,
      syncRepo: syncRepo,
    );

    // Seed Merchant & Branches
    await db.into(db.merchants).insert(
      MerchantsCompanion.insert(
        id: merchantId,
        businessName: 'متاجر الأمل',
        merchantCode: 'MER-001',
        businessPreset: 'clothing',
      ),
    );

    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branch1Id,
        merchantId: merchantId,
        name: 'فرع المعادي',
        branchCode: 'B-01',
      ),
    );

    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branch2Id,
        merchantId: merchantId,
        name: 'فرع مدينة نصر',
        branchCode: 'B-02',
      ),
    );

    await db.into(db.devices).insert(DevicesCompanion.insert(id: 'owner-test-device', merchantId: merchantId,
      branchId: Value(branch1Id), deviceName: 'Test register', platform: 'test'));
    final owner = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branch1Id,
      name: 'الحاج إبراهيم (المالك)',
      role: UserRole.owner,
      pin: '1234',
    );
    expect(await staffAuthService.switchActiveUser(userId: owner.id, pin: '1234'), isTrue);

    // Seed Cashier
    await db.into(db.users).insert(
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
    await db.into(db.customers).insert(
      CustomersCompanion.insert(
        id: customer1Id,
        merchantId: merchantId,
        name: 'عميل آجل 1',
        currentBalance: const Value(150000), // 1,500.00 EGP
      ),
    );

    // Seed Supplier with debt ("عليا")
    await db.into(db.suppliers).insert(
      SuppliersCompanion.insert(
        id: uuid.v4(),
        merchantId: merchantId,
        name: 'مورد البضاعة 1',
        currentBalance: const Value(200000), // 2,000.00 EGP
      ),
    );

    // Seed Completed Sales Today (Branch 1: 5,000, Branch 2: 3,000)
    await db.into(db.sales).insert(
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

    await db.into(db.sales).insert(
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
    await db.into(db.cashShifts).insert(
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
    await db.close();
  });

  group('OwnerRemoteRepositoryImpl Tests', () {
    test('getPulseMetrics returns aggregated multi-branch metrics and branch summaries', () async {
      final pulse = await repository.getPulseMetrics(merchantId);

      // Total Sales: 5,000 + 3,000 = 8,000.00 EGP (800,000 minor units)
      expect(pulse.totalSalesToday, equals(800000));
      expect(pulse.salesCountToday, equals(2));
      expect(pulse.totalReceivables, equals(150000));
      expect(pulse.totalPayables, equals(200000));
      expect(pulse.totalCashInDrawers, equals(100000));
      expect(pulse.branchSummaries.length, equals(2));

      final branch1 = pulse.branchSummaries.firstWhere((b) => b.branchId == branch1Id);
      expect(branch1.salesToday, equals(500000));
      expect(branch1.hasActiveShift, isTrue);
      expect(branch1.activeCashierName, equals('أحمد الكاشير'));

      final branch2 = pulse.branchSummaries.firstWhere((b) => b.branchId == branch2Id);
      expect(branch2.salesToday, equals(300000));
      expect(branch2.hasActiveShift, isFalse);
    });

    test('getPulseMetrics filters by branchId when specified', () async {
      final branch1Pulse = await repository.getPulseMetrics(merchantId, branchId: branch1Id);

      expect(branch1Pulse.totalSalesToday, equals(500000));
      expect(branch1Pulse.salesCountToday, equals(1));
    });

    test('getPendingDecisions loads pending items and maps sensitivity', () async {
      final req1Id = uuid.v4();
      final req2Id = uuid.v4();

      // Routine discount: 100.00 EGP (10,000 minor units <= 20,000)
      await db.into(db.approvalRequests).insert(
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
      await db.into(db.approvalRequests).insert(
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
      expect(sensitive.category, equals(DecisionCategory.creditLimitOverride));
      expect(sensitive.isSensitive, isTrue);
    });

    test('approveDecision atomically updates request, creates audit, and enqueues sync event', () async {
      final reqId = uuid.v4();
      await db.into(db.approvalRequests).insert(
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
        approvedByUserId: ownerId,
        note: 'موافق مع الخصم',
      );

      // 1. Verify approval request updated
      final updatedReq = await (db.select(db.approvalRequests)..where((tbl) => tbl.id.equals(reqId))).getSingle();
      expect(updatedReq.status, equals('approved'));
      expect(updatedReq.approvedByUserId, equals(ownerId));
      expect(updatedReq.reason, equals('موافق مع الخصم'));
      expect(updatedReq.resolvedAt, isNotNull);

      // 2. Verify sync_outbox event enqueued
      final outboxEvents = await syncRepo.watchOutboxEvents(merchantId).first;
      expect(outboxEvents.length, equals(1));
      final event = outboxEvents.first;
      expect(event.entityType, equals('approval_action'));
      expect(event.entityId, equals(reqId));
      expect(event.operation, equals('insert'));

      expect(event.payload['status'], equals('approved'));
      expect(event.payload['reviewerId'], equals(ownerId));
    });

    test('rejectDecision atomically updates request to rejected and enqueues sync event', () async {
      final reqId = uuid.v4();
      await db.into(db.approvalRequests).insert(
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
        rejectedByUserId: ownerId,
        reason: 'المبلغ غير معتمد هذا الشهر',
      );

      final updatedReq = await (db.select(db.approvalRequests)..where((tbl) => tbl.id.equals(reqId))).getSingle();
      expect(updatedReq.status, equals('rejected'));
      expect(updatedReq.reason, equals('المبلغ غير معتمد هذا الشهر'));

      final outboxEvents = await syncRepo.watchOutboxEvents(merchantId).first;
      final event = outboxEvents.first;
      expect(event.payload['status'], equals('rejected'));
      expect(event.payload['reason'], equals('المبلغ غير معتمد هذا الشهر'));
    });

    test('verifyOwnerPin returns true for correct owner PIN and false otherwise', () async {
      final isValid = await repository.verifyOwnerPin(merchantId, '1234');
      expect(isValid, isTrue);

      final isWrong = await repository.verifyOwnerPin(merchantId, '9999');
      expect(isWrong, isFalse);
    });
  });
}
