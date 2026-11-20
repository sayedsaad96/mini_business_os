import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/data/services/mock_cloud_sync_client.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:uuid/uuid.dart';

void main() {
  late AppDatabase db;
  late MockCloudSyncClient cloudClient;
  late ConnectivityService connectivityService;
  late SyncRepositoryImpl repository;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final branchId = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cloudClient = MockCloudSyncClient();
    connectivityService = ConnectivityService(autoStart: false);
    connectivityService.setMockStatus(true);
    repository = SyncRepositoryImpl(db, cloudClient, connectivityService);

    // Seed test merchant & branch for relational integrity
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M001',
            businessName: 'متجر الاختبار',
            businessPreset: 'general_trade',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            merchantId: merchantId,
            branchCode: 'B001',
            name: 'الفرع الرئيسي',
            createdAt: Value(DateTime.now()),
          ),
        );
  });

  tearDown(() async {
    connectivityService.dispose();
    await db.close();
  });

  group('SyncRepositoryImpl Tests', () {
    test('legacy sync keeps posting bundles pending even during forced sync', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'posting_bundle',
        entityId: 'transaction-1',
        operation: 'insert',
        payload: {'transaction_id': 'transaction-1'},
        version: 2,
      );
      await repository.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 'legacy-sale',
        operation: 'insert',
        payload: {'id': 'legacy-sale'},
      );

      final result = await repository.syncAll(merchantId: merchantId, force: true);

      expect(result.pushedCount, 1);
      expect(cloudClient.receivedEvents.single.entityId, 'legacy-sale');
      final events = await repository.watchOutboxEvents(merchantId).first;
      expect(events.singleWhere((event) => event.entityType == 'posting_bundle').status,
          SyncEventStatus.pending);
      expect(await repository.getPendingEventsCount(merchantId), 1);
    });

    test('enqueueEvent successfully inserts pending event into outbox', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 'sale-101',
        operation: 'insert',
        payload: {'id': 'sale-101', 'grandTotal': 5000},
      );

      final count = await repository.getPendingEventsCount(merchantId);
      expect(count, equals(1));

      final events = await repository.watchOutboxEvents(merchantId).first;
      expect(events.length, equals(1));
      expect(events.first.entityType, equals('sale'));
      expect(events.first.entityId, equals('sale-101'));
      expect(events.first.status, equals(SyncEventStatus.pending));
      expect(events.first.payload['grandTotal'], equals(5000));
      expect(events.first.version, equals(1));
    });

    test('watchPendingEventsCount emits updated counts', () async {
      final stream = repository.watchPendingEventsCount(merchantId);

      final expectation = expectLater(stream, emitsInOrder([0, 1, 2]));

      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'customer',
        entityId: 'c-1',
        operation: 'insert',
        payload: {'id': 'c-1'},
      );

      await Future.delayed(const Duration(milliseconds: 20));

      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'product',
        entityId: 'p-1',
        operation: 'update',
        payload: {'id': 'p-1'},
      );

      await expectation;
    });

    test('syncAll returns offline result when disconnected', () async {
      cloudClient.isConnected = false;

      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-1',
        operation: 'insert',
        payload: {'id': 'sale-1'},
      );

      final result = await repository.syncAll(merchantId: merchantId);

      expect(result.isConnected, isFalse);
      expect(result.pushedCount, equals(0));
      expect(result.errorMessage, isNotNull);

      // Event should remain pending
      final count = await repository.getPendingEventsCount(merchantId);
      expect(count, equals(1));
    });

    test('syncAll pushes pending events and transitions them to synced', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'sale',
        entityId: 'sale-200',
        operation: 'insert',
        payload: {'id': 'sale-200', 'total': 20000},
      );

      await repository.enqueueEvent(
        merchantId: merchantId,
        branchId: branchId,
        entityType: 'expense',
        entityId: 'exp-100',
        operation: 'insert',
        payload: {'id': 'exp-100', 'amount': 1500},
      );

      final result = await repository.syncAll(merchantId: merchantId, branchId: branchId);

      expect(result.isConnected, isTrue);
      expect(result.pushedCount, equals(2));
      expect(result.failedPushCount, equals(0));
      expect(cloudClient.receivedEvents.length, equals(2));

      // After sync, outbox entries should be synced
      final events = await repository.watchOutboxEvents(merchantId).first;
      expect(events.every((e) => e.status == SyncEventStatus.synced), isTrue);
      expect(events.every((e) => e.syncedAt != null), isTrue);

      // Pending count should now be 0
      final pending = await repository.getPendingEventsCount(merchantId);
      expect(pending, equals(0));
    });

    test('syncAll handles partial push failure and updates retryCount', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-ok',
        operation: 'insert',
        payload: {'id': 'sale-ok'},
      );

      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-fail',
        operation: 'insert',
        payload: {'id': 'sale-fail'},
      );

      final eventsBefore = await repository.watchOutboxEvents(merchantId).first;
      final failEvent = eventsBefore.firstWhere((e) => e.entityId == 'sale-fail');

      cloudClient.failEventIds.add(failEvent.id);

      final result = await repository.syncAll(merchantId: merchantId);

      expect(result.pushedCount, equals(1));
      expect(result.failedPushCount, equals(1));

      final eventsAfter = await repository.watchOutboxEvents(merchantId).first;
      final okEventAfter = eventsAfter.firstWhere((e) => e.entityId == 'sale-ok');
      final failEventAfter = eventsAfter.firstWhere((e) => e.entityId == 'sale-fail');

      expect(okEventAfter.status, equals(SyncEventStatus.synced));
      expect(failEventAfter.status, equals(SyncEventStatus.pending)); // retryCount is 1 (< 5)
      expect(failEventAfter.retryCount, equals(1));
      expect(failEventAfter.lastError, contains('Item-specific cloud sync error'));
    });

    test('syncAll marks event as failed when retryCount reaches 5', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-retry5',
        operation: 'insert',
        payload: {'id': 'sale-retry5'},
      );

      final event = (await repository.watchOutboxEvents(merchantId).first).first;

      // Pre-set retry count to 4
      await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(event.id))).write(
        const SyncOutboxCompanion(retryCount: Value(4)),
      );

      cloudClient.failEventIds.add(event.id);

      final result = await repository.syncAll(merchantId: merchantId);

      expect(result.failedPushCount, equals(1));

      final updatedEvent = (await repository.watchOutboxEvents(merchantId).first).first;
      expect(updatedEvent.status, equals(SyncEventStatus.failed));
      expect(updatedEvent.retryCount, equals(5));
    });

    test('retryFailedEvents resets failed events to pending with retryCount 0', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-to-retry',
        operation: 'insert',
        payload: {'id': 'sale-to-retry'},
      );

      final event = (await repository.watchOutboxEvents(merchantId).first).first;

      await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(event.id))).write(
        const SyncOutboxCompanion(
          status: Value('failed'),
          retryCount: Value(5),
          lastError: Value('Permanent timeout'),
        ),
      );

      await repository.retryFailedEvents(merchantId);

      final resetEvent = (await repository.watchOutboxEvents(merchantId).first).first;
      expect(resetEvent.status, equals(SyncEventStatus.pending));
      expect(resetEvent.retryCount, equals(0));
    });

    test('syncAll pulls and applies remote delta updates (user deactivation, product upsert, approval)', () async {
      final userId = uuid.v4();
      final unitId = uuid.v4();
      final productId = uuid.v4();
      final approvalId = uuid.v4();

      // Seed local unit
      await db.into(db.units).insert(
            UnitsCompanion.insert(
              id: unitId,
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'قطعة',
              symbol: 'قطعة',
              createdAt: Value(DateTime.now()),
            ),
          );

      // Seed local user
      await db.into(db.users).insert(
            UsersCompanion.insert(
              id: userId,
              merchantId: merchantId,
              name: 'كاشير 1',
              role: 'cashier',
              pinHash: 'hash123',
              isActive: const Value(true),
              createdAt: Value(DateTime.now()),
            ),
          );

      // Seed local product
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              id: productId,
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'منتج قديم',
              baseUnitId: unitId,
              defaultSellingPrice: 500,
              purchaseCost: 300,
              createdAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now()),
            ),
          );

      // Seed local approval request
      await db.into(db.approvalRequests).insert(
            ApprovalRequestsCompanion.insert(
              id: approvalId,
              merchantId: merchantId,
              branchId: branchId,
              requestedByUserId: userId,
              actionType: 'discount',
              targetEntityId: 'sale-1',
              targetEntityDescription: 'خصم فاتورة',
              requestedValue: '100',
              policyLimit: '50',
              status: 'pending',
              createdAt: Value(DateTime.now()),
            ),
          );

      // Prepare delta updates on cloud
      cloudClient.pendingRemoteUpdates.addAll([
        SyncRemoteUpdate(
          id: uuid.v4(),
          entityType: 'user',
          entityId: userId,
          action: 'revocation',
          data: {'is_active': false},
          timestamp: DateTime.now(),
        ),
        SyncRemoteUpdate(
          id: uuid.v4(),
          entityType: 'product',
          entityId: productId,
          action: 'upsert',
          data: {'name': 'منتج محدث', 'default_selling_price': 750},
          timestamp: DateTime.now(),
        ),
        SyncRemoteUpdate(
          id: uuid.v4(),
          entityType: 'approval_request',
          entityId: approvalId,
          action: 'approval',
          data: {'status': 'approvedLocally', 'decision_notes': 'موافق من المدير'},
          timestamp: DateTime.now(),
        ),
      ]);

      // Sync (with empty outbox)
      final result = await repository.syncAll(merchantId: merchantId, branchId: branchId);

      expect(result.pulledCount, equals(3));

      // Verify user revoked locally
      final user = await (db.select(db.users)..where((tbl) => tbl.id.equals(userId))).getSingle();
      expect(user.isActive, isFalse);

      // Verify product updated locally
      final product = await (db.select(db.products)..where((tbl) => tbl.id.equals(productId))).getSingle();
      expect(product.name, equals('منتج محدث'));
      expect(product.defaultSellingPrice, equals(750));

      // Verify approval updated locally
      final approval = await (db.select(db.approvalRequests)..where((tbl) => tbl.id.equals(approvalId))).getSingle();
      expect(approval.status, equals('approvedLocally'));
      expect(approval.reason, equals('موافق من المدير'));
    });
  });
}
