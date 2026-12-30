import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/checkout_approval_required.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/manager_override_dialog.dart';
import 'package:mini_business_os/features/owner/data/repositories/owner_remote_repository_impl.dart';
import 'package:mini_business_os/features/owner/domain/repositories/owner_remote_repository.dart';
import 'package:mini_business_os/features/owner/domain/services/owner_cloud_client.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/repositories/sync_repository.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';
import 'package:uuid/uuid.dart';

import '../../support/staff_pin_fixture.dart';

class _FakeDecisionCloudClient implements CloudSyncClient, OwnerCloudClient {
  bool connected = true;
  bool decisionsSupported = true;
  final List<Map<String, dynamic>> serverDecisions = [];
  final List<SyncRemoteUpdate> controlUpdates = [];
  int _cursorSeq = 0;
  int resolveCalls = 0;
  int consumeCalls = 0;
  int createCalls = 0;
  Map<String, dynamic>? lastResolve;

  @override
  bool get supportsOwnerDecisions => connected && decisionsSupported;

  @override
  bool get supportsOwnerPulse => connected;

  @override
  Future<bool> checkConnection() async => connected;

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    return SyncPushResult(
      successfulEventIds: events.map((e) => e.id).toList(),
      failedEventErrors: const {},
    );
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    if (scope != SyncScope.control) {
      return const SyncDelta(updates: [], nextCursor: 'posting-cursor');
    }
    final batch = List<SyncRemoteUpdate>.of(controlUpdates);
    controlUpdates.clear();
    if (batch.isNotEmpty) _cursorSeq++;
    return SyncDelta(updates: batch, nextCursor: 'control-$_cursorSeq');
  }

  @override
  Future<Map<String, dynamic>> createDecisionRequest({
    required String requestedBy,
    required String actionType,
    String? targetEntityId,
    String? targetDescription,
    required int requestedValue,
    required int policyLimit,
    required String transactionId,
    int revisionNumber = 1,
    required String payloadHash,
    required String policyVersion,
    DateTime? expiresAt,
  }) async {
    createCalls++;
    final id = 'srv-dec-$createCalls';
    final row = <String, dynamic>{
      'id': id,
      'branch_id': 'branch-1',
      'requested_by': requestedBy,
      'action_type': actionType,
      'target_entity_id': targetEntityId,
      'target_description': targetDescription,
      'requested_value': requestedValue,
      'policy_limit': policyLimit,
      'status': 'pending',
      'transaction_id': transactionId,
      'revision_number': revisionNumber,
      'payload_hash': payloadHash,
      'policy_version': policyVersion,
      'expires_at': expiresAt?.toUtc().toIso8601String(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    serverDecisions.add(row);
    return Map<String, dynamic>.of(row);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchDecisions({
    String? branchId,
    String? status,
    int limit = 50,
  }) async {
    return serverDecisions
        .where((row) => branchId == null || row['branch_id'] == branchId)
        .where((row) => status == null || row['status'] == status)
        .take(limit)
        .map((row) => Map<String, dynamic>.of(row))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> resolveDecision({
    required String requestId,
    required String decision,
    required String reviewerId,
    String? note,
    bool emergencyOverride = false,
  }) async {
    resolveCalls++;
    lastResolve = {
      'request_id': requestId,
      'decision': decision,
      'reviewer_id': reviewerId,
      'note': note,
    };
    final row = serverDecisions.firstWhere((r) => r['id'] == requestId);
    final resolvedAt = DateTime.now().toUtc().toIso8601String();
    row['status'] = decision;
    row['reviewer_id'] = reviewerId;
    row['reviewer_device_id'] = 'owner-mobile-device-99';
    row['reason'] = note;
    row['resolved_at'] = resolvedAt;
    controlUpdates.add(
      SyncRemoteUpdate(
        id: 'upd-$requestId-$resolveCalls',
        entityType: 'approval_request',
        entityId: requestId,
        action: 'decision',
        data: {
          'status': decision,
          'reviewer_id': reviewerId,
          'reviewer_device_id': 'owner-mobile-device-99',
          'reason': note,
          'resolved_at': resolvedAt,
        },
        timestamp: DateTime.now().toUtc(),
      ),
    );
    return Map<String, dynamic>.of(row);
  }

  @override
  Future<Map<String, dynamic>> consumeDecision({
    required String requestId,
    required String transactionId,
    required String payloadHash,
    required String policyVersion,
  }) async {
    consumeCalls++;
    final row = serverDecisions.firstWhere((r) => r['id'] == requestId);
    if (row['status'] != 'approved') {
      throw StateError('decision request is not approved');
    }
    if (row['transaction_id'] != transactionId ||
        row['payload_hash'] != payloadHash ||
        row['policy_version'] != policyVersion) {
      throw StateError('binding mismatch');
    }
    row['status'] = 'consumed';
    row['consumed_at'] = DateTime.now().toUtc().toIso8601String();
    row['consumed_transaction_id'] = transactionId;
    return Map<String, dynamic>.of(row);
  }

  @override
  Future<OwnerCloudPulse?> fetchOwnerPulse({String? branchId}) async => null;
}

void main() {
  const uuid = Uuid();
  late AppDatabase db;
  late StaffRepositoryImpl staffRepo;
  late StaffAuthServiceImpl staffAuth;
  late PolicyRepositoryImpl policyRepo;
  late LocalPostingApprovals localApprovals;
  late _FakeDecisionCloudClient cloud;
  late ConnectivityService connectivity;
  late SyncRepositoryImpl syncRepo;
  late String merchantId;
  late String branch1Id;
  late String branch2Id;
  late String ownerId;
  late String cashierId;

  setUp(() async {
    await getIt.reset();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    staffRepo = StaffRepositoryImpl(
      db,
      credentials: testStaffPinCredentials(db),
    );
    staffAuth = StaffAuthServiceImpl(
      staffRepo,
      ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)),
    );
    policyRepo = PolicyRepositoryImpl(db);
    localApprovals = LocalPostingApprovals(db, staffAuth, policyRepo);
    cloud = _FakeDecisionCloudClient();
    connectivity = ConnectivityService(autoStart: false)..setMockStatus(true);
    syncRepo = SyncRepositoryImpl(db, cloud, connectivity);

    merchantId = 'mer-1';
    branch1Id = 'branch-1';
    branch2Id = 'branch-2';

    await db.into(db.merchants).insert(
      MerchantsCompanion.insert(
        id: merchantId,
        merchantCode: 'MER-1',
        businessName: 'متجر الأمل',
        businessPreset: 'general_trade',
      ),
    );
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branch1Id,
        merchantId: merchantId,
        branchCode: 'B1',
        name: 'فرع المعادي',
      ),
    );
    await db.into(db.branches).insert(
      BranchesCompanion.insert(
        id: branch2Id,
        merchantId: merchantId,
        branchCode: 'B2',
        name: 'فرع مدينة نصر',
      ),
    );
    await db.into(db.devices).insert(
      DevicesCompanion.insert(
        id: 'dev-1',
        merchantId: merchantId,
        branchId: Value(branch1Id),
        deviceName: 'POS 1',
        platform: 'test',
      ),
    );

    final owner = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branch1Id,
      name: 'صاحب المشروع',
      role: UserRole.owner,
      pin: '1234',
    );
    ownerId = owner.id;

    final cashier = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branch1Id,
      name: 'كاشير 1',
      role: UserRole.cashier,
      pin: '5678',
    );
    cashierId = cashier.id;

    await policyRepo.savePolicy(
      PolicyLimit(
        id: uuid.v4(),
        merchantId: merchantId,
        role: UserRole.cashier,
        maxDiscountPercent: 5,
        maxRefundAmount: const Money(5000),
        maxExpenseAmount: const Money(10000),
        maxShiftVariance: const Money(5000),
        emergencyManagerCapPercent: 0,
      ),
    );
    await policyRepo.savePolicy(
      PolicyLimit(
        id: uuid.v4(),
        merchantId: merchantId,
        role: UserRole.manager,
        maxDiscountPercent: 10,
        maxRefundAmount: const Money(10000),
        maxExpenseAmount: const Money(20000),
        maxShiftVariance: const Money(10000),
        emergencyManagerCapPercent: 0,
      ),
    );
  });

  tearDown(() async {
    staffAuth.dispose();
    await getIt.reset();
    await db.close();
  });

  group('Remote Owner Mobile repository', () {
    test('lists pending and resolved decisions across branches and resolves routine & sensitive items', () async {
      expect(await staffAuth.switchActiveUser(userId: ownerId, pin: '1234'), isTrue);
      final ownerRepo = OwnerRemoteRepositoryImpl(
        db: db,
        staffAuth: staffAuth,
        syncRepo: syncRepo,
        reports: ReportRepositoryImpl(db),
        cloudClient: cloud,
        usesOwnerDevice: () => true,
      );

      cloud.serverDecisions.addAll([
        {
          'id': 'd-routine',
          'branch_id': branch2Id,
          'requested_by': 'remote-cashier-2',
          'action_type': 'discount',
          'target_description': 'خصم 10% عميل دائم',
          'requested_value': 5000,
          'policy_limit': 1000,
          'status': 'pending',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'id': 'd-sensitive',
          'branch_id': branch1Id,
          'requested_by': cashierId,
          'action_type': 'discount',
          'target_description': 'خصم 30% فاتورة كبيرة',
          'requested_value': 30000,
          'policy_limit': 5000,
          'status': 'pending',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
        {
          'id': 'd-done',
          'branch_id': branch2Id,
          'requested_by': 'remote-cashier-2',
          'action_type': 'expense',
          'target_description': 'فاتورة مياه',
          'requested_value': 12000,
          'policy_limit': 10000,
          'status': 'approved',
          'reviewer_id': ownerId,
          'reason': 'معتمد',
          'resolved_at': DateTime.now().toUtc().toIso8601String(),
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      ]);

      final pending = await ownerRepo.getPendingDecisions(merchantId);
      expect(pending.map((d) => d.id), ['d-routine', 'd-sensitive']);
      expect(pending.first.branchName, 'فرع مدينة نصر');

      final watched = await ownerRepo.watchPendingDecisions(merchantId).first;
      expect(watched.map((d) => d.id), ['d-routine', 'd-sensitive']);

      final resolved = await ownerRepo.getResolvedDecisions(merchantId);
      expect(resolved.map((d) => d.id), ['d-done']);

      // Approve routine decision on another branch without PIN
      await ownerRepo.approveDecision(
        merchantId: merchantId,
        decisionId: 'd-routine',
      );
      expect(cloud.lastResolve?['decision'], 'approved');
      // Approval alone never posts locally
      expect(await db.select(db.postingApprovals).get(), isEmpty);

      // Sensitive decision requires owner PIN
      await expectLater(
        ownerRepo.approveDecision(
          merchantId: merchantId,
          decisionId: 'd-sensitive',
        ),
        throwsStateError,
      );
      await ownerRepo.approveDecision(
        merchantId: merchantId,
        decisionId: 'd-sensitive',
        pin: '1234',
      );
      expect(cloud.lastResolve?['request_id'], 'd-sensitive');

      // Rejection records reason
      cloud.serverDecisions.add({
        'id': 'd-reject',
        'branch_id': branch2Id,
        'requested_by': 'remote-cashier-2',
        'action_type': 'discount',
        'target_description': 'خصم مبالغ فيه',
        'requested_value': 5000,
        'policy_limit': 0,
        'status': 'pending',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await ownerRepo.rejectDecision(
        merchantId: merchantId,
        decisionId: 'd-reject',
        reason: 'الخصم أعلى من المسموح',
      );
      expect(cloud.lastResolve?['decision'], 'rejected');
      expect(cloud.lastResolve?['note'], 'الخصم أعلى من المسموح');
    });
  });

  group('Shop writer to remote owner approval roundtrip', () {
    test('creates request, syncs approval from separate owner device UUID, consumes once, and grants posting authority', () async {
      expect(await staffAuth.switchActiveUser(userId: cashierId, pin: '5678'), isTrue);
      final session = staffAuth.activeSession!;
      final writerRepo = OwnerRemoteRepositoryImpl(
        db: db,
        staffAuth: staffAuth,
        syncRepo: syncRepo,
        reports: ReportRepositoryImpl(db),
        cloudClient: cloud,
        usesOwnerDevice: () => false,
      );

      expect(await writerRepo.checkRemoteApprovalAvailable(), isTrue);

      final request = PostingRequest(
        transactionId: 'sale-remote-1',
        action: saleCheckoutAction,
        payloadHash: 'hash-sale-remote-1',
        merchantId: merchantId,
        branchId: branch1Id,
        sessionId: session.id,
        checkoutTerms: const CheckoutApprovalTerms(
          documentRevision: '1',
          amountMinor: 75000,
          currency: 'EGP',
          catalogGrossMinor: 100000,
          discountMinor: 25000,
        ),
      );
      final context = PostingContext(
        merchantId: merchantId,
        branchId: branch1Id,
        deviceId: session.deviceId,
        writerEpoch: 1,
        actorId: cashierId,
        sessionId: session.id,
      );

      CheckoutApprovalRequired? requiredReview;
      try {
        await localApprovals.authorize(request, context);
      } on CheckoutApprovalRequired catch (r) {
        requiredReview = r;
      }
      expect(requiredReview, isNotNull);
      expect(requiredReview!.requiredRole, UserRole.owner);

      // Submit request from shop writer to cloud
      final created = await writerRepo.createDecisionRequest(
        merchantId: merchantId,
        branchId: branch1Id,
        actionType: 'discount',
        targetEntityId: request.transactionId,
        targetDescription: 'فاتورة نقطة بيع — خصم 250.00 ج.م',
        requestedValue: 25000,
        policyLimit: 0,
        transactionId: request.transactionId,
        payloadHash: request.payloadHash,
        policyVersion: requiredReview.policyRevision,
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
      );
      expect(cloud.createCalls, 1);

      // Remote mobile owner (with a different local user UUID) approves it
      await cloud.resolveDecision(
        requestId: created.id,
        decision: 'approved',
        reviewerId: 'remote-owner-mobile-uuid',
        note: 'موافق عن بُعد',
      );

      // Shop writer syncs control plane to receive approval
      final syncResult = await syncRepo.syncAll(
        merchantId: merchantId,
        branchId: branch1Id,
      );
      expect(syncResult.pulledCount, 1);

      // Consume decision once and convert into a local posting grant
      await writerRepo.consumeDecision(
        merchantId: merchantId,
        branchId: branch1Id,
        decisionId: created.id,
        transactionId: request.transactionId,
        payloadHash: request.payloadHash,
        policyVersion: requiredReview.policyRevision,
      );
      expect(cloud.consumeCalls, 1);

      final grantId = await localApprovals.grantFromRemoteApproval(
        requiredReview,
        decisionId: created.id,
      );
      expect(grantId, created.id);

      final authorizedRequest = PostingRequest(
        transactionId: request.transactionId,
        action: request.action,
        payloadHash: request.payloadHash,
        approvalId: grantId,
        merchantId: request.merchantId,
        branchId: request.branchId,
        sessionId: request.sessionId,
        checkoutTerms: request.checkoutTerms,
      );
      // Authorizing succeeds once
      await localApprovals.authorize(authorizedRequest, context);
      // Replay is rejected
      await expectLater(
        localApprovals.authorize(authorizedRequest, context),
        throwsStateError,
      );
      // Preserves remote reviewer metadata for audit
      final auditRow = await (db.select(db.approvalRequests)
            ..where((r) => r.id.equals(created.id)))
          .getSingle();
      expect(auditRow.approvedByUserId, 'remote-owner-mobile-uuid');
      expect(auditRow.reviewerDeviceId, 'owner-mobile-device-99');
    });
  });

  group('ManagerOverrideDialog remote approval widget', () {
    testWidgets('shows remote approval button, waits, returns approvalId on approve, and shows reason on reject', (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      expect(await staffAuth.switchActiveUser(userId: cashierId, pin: '5678'), isTrue);
      final session = staffAuth.activeSession!;
      final widgetSyncRepo = SyncRepositoryImpl(db, cloud, connectivity);
      final writerRepo = OwnerRemoteRepositoryImpl(
        db: db,
        staffAuth: staffAuth,
        syncRepo: widgetSyncRepo,
        reports: ReportRepositoryImpl(db),
        cloudClient: cloud,
        usesOwnerDevice: () => false,
      );

      getIt.registerSingleton<AppDatabase>(db);
      getIt.registerSingleton<StaffAuthService>(staffAuth);
      getIt.registerSingleton<LocalPostingApprovals>(localApprovals);
      getIt.registerSingleton<OwnerRemoteRepository>(writerRepo);
      getIt.registerSingleton<SyncRepository>(widgetSyncRepo);

      final request = PostingRequest(
        transactionId: 'sale-widget-1',
        action: saleCheckoutAction,
        payloadHash: 'hash-widget-1',
        merchantId: merchantId,
        branchId: branch1Id,
        sessionId: session.id,
        checkoutTerms: const CheckoutApprovalTerms(
          documentRevision: '1',
          amountMinor: 75000,
          currency: 'EGP',
          catalogGrossMinor: 100000,
          discountMinor: 25000,
        ),
      );
      final context = PostingContext(
        merchantId: merchantId,
        branchId: branch1Id,
        deviceId: session.deviceId,
        writerEpoch: 1,
        actorId: cashierId,
        sessionId: session.id,
      );

      CheckoutApprovalRequired? review;
      try {
        await localApprovals.authorize(request, context);
      } on CheckoutApprovalRequired catch (r) {
        review = r;
      }

      String? returnedId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  returnedId = await showDialog<String>(
                    context: ctx,
                    builder: (_) => ManagerOverrideDialog.forCheckout(review!),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final remoteBtn = find.byKey(const Key('request-remote-owner-approval-btn'));
      expect(remoteBtn, findsOneWidget);

      Future<void> pumpUntilGone(Finder finder) async {
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (finder.evaluate().isEmpty) return;
        }
      }

      // Flow 1: Send request -> rejected with reason
      await tester.ensureVisible(remoteBtn);
      await tester.tap(remoteBtn);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 25));
        if (cloud.serverDecisions.isNotEmpty) break;
      }
      expect(find.byKey(const Key('remote-approval-waiting-panel')), findsOneWidget);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final firstId = cloud.serverDecisions.first['id'] as String;
      await cloud.resolveDecision(
        requestId: firstId,
        decision: 'rejected',
        reviewerId: 'remote-owner-mobile-uuid',
        note: 'الخصم مرفوض',
      );
      final checkBtn = find.byKey(const Key('remote-approval-check-now-btn'));
      await tester.ensureVisible(checkBtn);
      await tester.pump();
      await tester.tap(checkBtn);
      await pumpUntilGone(find.byKey(const Key('remote-approval-waiting-panel')));
      expect(find.byKey(const Key('remote-approval-waiting-panel')), findsNothing);
      expect(find.textContaining('الخصم مرفوض'), findsOneWidget);

      // Flow 2: Re-send -> approved -> returns approvalId
      await tester.ensureVisible(remoteBtn);
      await tester.pump();
      await tester.tap(remoteBtn);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 25));
        if (cloud.serverDecisions.length >= 2) break;
      }
      expect(find.byKey(const Key('remote-approval-waiting-panel')), findsOneWidget);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final secondId = cloud.serverDecisions.last['id'] as String;
      await cloud.resolveDecision(
        requestId: secondId,
        decision: 'approved',
        reviewerId: 'remote-owner-mobile-uuid',
      );
      final checkBtn2 = find.byKey(const Key('remote-approval-check-now-btn'));
      await tester.ensureVisible(checkBtn2);
      await tester.pump();
      await tester.tap(checkBtn2);
      await pumpUntilGone(find.byKey(const Key('remote-approval-waiting-panel')));
      await tester.pumpAndSettle();

      expect(returnedId, secondId);
      expect(cloud.consumeCalls, 1);
    });
  });
}
