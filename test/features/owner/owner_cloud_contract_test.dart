import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/owner/data/repositories/owner_remote_repository_impl.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:uuid/uuid.dart';

import '../../support/mock_cloud_sync_client.dart';
import '../../support/staff_pin_fixture.dart';

/// Contract between the owner experience and the cloud boundary.
///
/// The owner shell reads acknowledged data only, records a one-way decision
/// transition with a verified reviewer identity, and treats a retired writer
/// as read-only while keeping its committed events for review.
void main() {
  late AppDatabase db;
  late StaffAuthServiceImpl staffAuthService;
  late MockCloudSyncClient cloudClient;
  late ConnectivityService connectivity;
  late SyncRepositoryImpl syncRepo;
  late OwnerRemoteRepositoryImpl repository;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final otherMerchantId = uuid.v4();
  final branchId = uuid.v4();
  late String ownerId;
  final cashierId = uuid.v4();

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
    cloudClient = MockCloudSyncClient();
    connectivity = ConnectivityService(autoStart: false);
    connectivity.setMockStatus(true);
    syncRepo = SyncRepositoryImpl(db, cloudClient, connectivity);
    repository = OwnerRemoteRepositoryImpl(
      db: db,
      staffAuth: staffAuthService,
      syncRepo: syncRepo,
      reports: ReportRepositoryImpl(db),
    );

    await db.into(db.merchants).insert(
      MerchantsCompanion.insert(
        id: merchantId,
        businessName: 'متاجر الأمل',
        merchantCode: 'MER-001',
        businessPreset: 'clothing',
      ),
    );
    // A second tenant to prove isolation.
    await db.into(db.merchants).insert(
      MerchantsCompanion.insert(
        id: otherMerchantId,
        businessName: 'تاجر آخر',
        merchantCode: 'MER-002',
        businessPreset: 'general_trade',
      ),
    );
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branchId,
        merchantId: merchantId,
        name: 'الفرع الرئيسي',
        branchCode: 'B-01',
      ),
    );
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: 'other-branch',
        merchantId: otherMerchantId,
        name: 'فرع التاجر الآخر',
        branchCode: 'X-01',
      ),
    );
    await db.into(db.devices).insert(
      DevicesCompanion.insert(
        id: 'branch-device',
        merchantId: merchantId,
        branchId: Value(branchId),
        deviceName: 'كاشير الفرع',
        platform: 'test',
      ),
    );
    final owner = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branchId,
      name: 'المالك',
      role: UserRole.owner,
      pin: '1234',
    );
    ownerId = owner.id;
    await staffAuthService.switchActiveUser(userId: owner.id, pin: '1234');
    await db.into(db.users).insert(
      UsersCompanion.insert(
        id: cashierId,
        merchantId: merchantId,
        branchId: Value(branchId),
        name: 'الكاشير',
        role: 'cashier',
        pinHash: 'dummy',
        isActive: const Value(true),
      ),
    );
  });

  tearDown(() async {
    staffAuthService.dispose();
    await db.close();
  });

  Future<String> seedRequest({String status = 'pending'}) async {
    final id = uuid.v4();
    await db.into(db.approvalRequests).insert(
      ApprovalRequestsCompanion.insert(
        id: id,
        merchantId: merchantId,
        branchId: branchId,
        requestedByUserId: cashierId,
        actionType: 'discount',
        targetEntityId: 'sale-$id',
        targetEntityDescription: 'طلب خصم',
        requestedValue: '100',
        policyLimit: '100',
        status: status,
      ),
    );
    return id;
  }

  SyncRemoteUpdate approvalUpdate(String requestId, String status) =>
      SyncRemoteUpdate(
        id: 'srv-$requestId',
        entityType: 'approval_request',
        entityId: requestId,
        action: 'approval',
        data: {'status': status, 'decision_notes': 'قرار الخادم'},
        timestamp: DateTime(2026, 11, 20),
      );

  group('server decision application', () {
    test('an acknowledged decision resolves a pending row exactly once',
        () async {
      final id = await seedRequest();
      cloudClient.pendingRemoteUpdates.add(approvalUpdate(id, 'approvedLocally'));

      final session = await syncRepo.syncAll(merchantId: merchantId);
      expect(session.pulledCount, 1);
      final row = await (db.select(db.approvalRequests)
            ..where((r) => r.id.equals(id)))
          .getSingle();
      expect(row.status, 'approvedLocally');
      expect(row.resolvedAt, DateTime(2026, 11, 20));

      // Re-delivery of the same acknowledged update (lost cursor) is a no-op.
      cloudClient.pendingRemoteUpdates.add(approvalUpdate(id, 'approvedLocally'));
      final retry = await syncRepo.syncAll(merchantId: merchantId);
      expect(retry.pulledCount, 0);
      final afterRetry =
          await (db.select(db.approvalRequests)..where((r) => r.id.equals(id)))
              .getSingle();
      expect(afterRetry.status, 'approvedLocally');
    });

    test('a decision update for another tenant or a resolved row is ignored',
        () async {
      final otherTenantRequest = uuid.v4();
      await db.into(db.approvalRequests).insert(
        ApprovalRequestsCompanion.insert(
          id: otherTenantRequest,
          merchantId: otherMerchantId,
          branchId: 'other-branch',
          requestedByUserId: cashierId,
          actionType: 'discount',
          targetEntityId: 'sale-x',
          targetEntityDescription: 'طلب تاجر آخر',
          requestedValue: '100',
          policyLimit: '100',
          status: 'pending',
        ),
      );
      final resolvedHere = await seedRequest(status: 'approved');

      cloudClient.pendingRemoteUpdates.addAll([
        approvalUpdate(otherTenantRequest, 'approvedLocally'),
        approvalUpdate(resolvedHere, 'rejected'),
      ]);
      final session = await syncRepo.syncAll(merchantId: merchantId);
      expect(session.pulledCount, 0);
      expect(
        (await db.select(db.approvalRequests).get()).map((r) => r.status),
        containsAllInOrder(<String>['pending', 'approved']),
      );
    });

    test('an unsupported decision payload fails the session loudly',
        () async {
      final id = await seedRequest();
      cloudClient.pendingRemoteUpdates.add(approvalUpdate(id, 'maybe'));
      final session = await syncRepo.syncAll(merchantId: merchantId);
      expect(session.errorMessage, isNotNull);
      // Nothing was applied and the pull cursor did not advance.
      expect(
        (await db.select(db.approvalRequests).getSingle()).status,
        'pending',
      );
      expect(await db.select(db.syncPullCursors).get(), isEmpty);
    });

    test('a local owner decision is never auto-posted by the decision flow',
        () async {
      final id = await seedRequest();
      await repository.approveDecision(
        merchantId: merchantId,
        decisionId: id,
        note: 'موافق',
      );
      final events = await db.select(db.syncOutbox).get();
      expect(events, hasLength(1));
      expect(events.single.entityType, 'decision_resolution');
      final payload =
          jsonDecode(events.single.payload) as Map<String, dynamic>;
      expect(payload['reviewerId'], ownerId);
      // The decision inbox only records the outcome; posting the underlying
      // transaction stays with the branch device that raised the request.
      expect(await db.select(db.postingApprovals).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
    });

    test('create and consume enforce binding, expiry, one-time use, and reviewer metadata',
        () async {
      final created = await repository.createDecisionRequest(
        merchantId: merchantId,
        branchId: branchId,
        actionType: 'discount',
        targetEntityId: 'sale-b2',
        targetDescription: 'خصم عميل VIP',
        requestedValue: 150,
        policyLimit: 100,
        transactionId: 'tx-b2',
        payloadHash: 'hash-b2',
        policyVersion: 'v2',
        expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      );
      final retry = await repository.createDecisionRequest(
        merchantId: merchantId,
        branchId: branchId,
        actionType: 'discount',
        targetEntityId: 'sale-b2',
        targetDescription: 'خصم عميل VIP',
        requestedValue: 150,
        policyLimit: 100,
        transactionId: 'tx-b2',
        payloadHash: 'hash-b2',
        policyVersion: 'v2',
        expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      );
      expect(retry.id, created.id);

      // Server decision update carries reviewer identity, device, and emergency override.
      cloudClient.pendingRemoteUpdates.add(
        SyncRemoteUpdate(
          id: 'srv-dec-v2',
          entityType: 'approval_request',
          entityId: created.id,
          action: 'decision',
          data: {
            'status': 'approved',
            'reviewer_id': ownerId,
            'reviewer_device_id': 'owner-pad-1',
            'emergency_override': true,
            'reason': 'موافقة طارئة',
            'resolved_at': '2026-12-25T01:00:00Z',
          },
          timestamp: DateTime.utc(2026, 12, 25, 1),
        ),
      );
      final session = await syncRepo.syncAll(merchantId: merchantId);
      expect(session.pulledCount, 1);
      final approved = await (db.select(db.approvalRequests)
            ..where((r) => r.id.equals(created.id)))
          .getSingle();
      expect(approved.status, 'approved');
      expect(approved.approvedByUserId, ownerId);
      expect(approved.reviewerDeviceId, 'owner-pad-1');
      expect(approved.emergencyOverride, isTrue);
      // Approval alone never posts anything.
      expect(await db.select(db.postingReceipts).get(), isEmpty);

      // Changed payload hash or policy version cannot consume.
      await expectLater(
        repository.consumeDecision(
          merchantId: merchantId,
          branchId: branchId,
          decisionId: created.id,
          transactionId: 'tx-b2',
          payloadHash: 'different-hash',
          policyVersion: 'v2',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.consumeDecision(
          merchantId: merchantId,
          branchId: branchId,
          decisionId: created.id,
          transactionId: 'tx-b2',
          payloadHash: 'hash-b2',
          policyVersion: 'v99',
        ),
        throwsStateError,
      );

      // Cross-branch consume denied.
      await expectLater(
        repository.consumeDecision(
          merchantId: merchantId,
          branchId: 'other-branch',
          decisionId: created.id,
          transactionId: 'tx-b2',
          payloadHash: 'hash-b2',
          policyVersion: 'v2',
        ),
        throwsStateError,
      );

      // Exact match consumes once; replay fails.
      await repository.consumeDecision(
        merchantId: merchantId,
        branchId: branchId,
        decisionId: created.id,
        transactionId: 'tx-b2',
        payloadHash: 'hash-b2',
        policyVersion: 'v2',
      );
      await expectLater(
        repository.consumeDecision(
          merchantId: merchantId,
          branchId: branchId,
          decisionId: created.id,
          transactionId: 'tx-b2',
          payloadHash: 'hash-b2',
          policyVersion: 'v2',
        ),
        throwsStateError,
      );
      final consumed = await (db.select(db.approvalRequests)
            ..where((r) => r.id.equals(created.id)))
          .getSingle();
      expect(consumed.status, 'consumed');
      expect(consumed.consumedTransactionId, 'tx-b2');
      expect(consumed.consumedAt, isNotNull);

      // Expired pending decision cannot be approved.
      final overdue = await repository.createDecisionRequest(
        merchantId: merchantId,
        branchId: branchId,
        actionType: 'discount',
        targetEntityId: 'sale-exp',
        targetDescription: 'منتهي',
        requestedValue: 100,
        policyLimit: 50,
        transactionId: 'tx-exp',
        payloadHash: 'hash-exp',
        policyVersion: 'v2',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      await expectLater(
        repository.approveDecision(
          merchantId: merchantId,
          decisionId: overdue.id,
          note: 'late',
        ),
        throwsStateError,
      );
      final expiredRow = await (db.select(db.approvalRequests)
            ..where((r) => r.id.equals(overdue.id)))
          .getSingle();
      expect(expiredRow.status, 'expired');
    });
  });

  group('writer retirement and device replacement', () {
    test('a revoked writer keeps committed events and loses write access',
        () async {
      // The cashier commits an event before being disabled.
      await syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 'sale-1',
        operation: 'insert',
        payload: {'id': 'sale-1'},
      );

      cloudClient.pendingRemoteUpdates.add(
        SyncRemoteUpdate(
          id: 'srv-revoke',
          entityType: 'user',
          entityId: cashierId,
          action: 'revocation',
          data: const {},
          timestamp: DateTime(2026, 11, 20),
        ),
      );
      final session = await syncRepo.syncAll(merchantId: merchantId);
      expect(session.pulledCount, 1);

      final cashier =
          await (db.select(db.users)..where((u) => u.id.equals(cashierId)))
              .getSingle();
      expect(cashier.isActive, isFalse);
      // The retired writer's committed history is preserved for review.
      final events = await db.select(db.syncOutbox).get();
      expect(events.map((e) => e.entityId), contains('sale-1'));

      // Re-opening the revoked writer's session is refused.
      await expectLater(
        staffAuthService.switchActiveUser(userId: cashierId, pin: '1234'),
        completion(isFalse),
      );
    });

    test('the owner shell labels unacknowledged data as local-only', () async {
      final pulse = await repository.getPulseMetrics(merchantId);
      expect(pulse.freshness.isLocalOnly, isTrue);
      expect(pulse.freshness.lastSyncedAt, isNull);
      expect(pulse.freshness.label, 'بيانات محلية');
      expect(pulse.branchSummaries.map((b) => b.isLocalOnly), everyElement(isTrue));
    });
  });
}
