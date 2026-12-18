import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/licence_refresh_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/repositories/sync_repository.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';
import 'package:uuid/uuid.dart';

import '../../support/licence_fixture.dart';
import '../../support/mock_cloud_sync_client.dart';

class _ControlledCloudClient extends MockCloudSyncClient {
  final Future<SyncPushResult> Function(List<SyncEvent>) push;

  _ControlledCloudClient(this.push);

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) => push(events);
}

class _LicenceRefreshingClient extends MockCloudSyncClient
    implements LicenceRefreshingClient {
  _LicenceRefreshingClient(this._result) : _failure = null;
  _LicenceRefreshingClient.failing(this._failure) : _result = null;

  final LicenceRefreshResult? _result;
  final Object? _failure;

  @override
  Future<LicenceRefreshResult?> refreshLicence() async {
    final failure = _failure;
    if (failure != null) throw failure;
    return _result;
  }
}

void main() {
  late AppDatabase db;
  late MockCloudSyncClient cloudClient;
  late ConnectivityService connectivityService;
  late SyncRepositoryImpl repository;
  const uuid = Uuid();
  final licenceKey = TestLicenceKey();

  final merchantId = uuid.v4();
  final branchId = uuid.v4();

  Future<void> setUpRepository() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cloudClient = MockCloudSyncClient();
    connectivityService = ConnectivityService(autoStart: false);
    connectivityService.setMockStatus(true);
    repository = SyncRepositoryImpl(db, cloudClient, connectivityService);

    // Seed test merchant & branch for relational integrity
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M001',
            businessName: 'متجر الاختبار',
            businessPreset: 'general_trade',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branchId,
            merchantId: merchantId,
            branchCode: 'B001',
            name: 'الفرع الرئيسي',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'device-1',
            merchantId: merchantId,
            branchId: Value(branchId),
            deviceName: 'كاشير 1',
            platform: 'windows',
          ),
        );
  }

  Future<void> queueSale(String id, {String? inBranch}) =>
      repository.enqueueEvent(
        merchantId: merchantId,
        branchId: inBranch,
        entityType: 'sale',
        entityId: id,
        operation: 'insert',
        payload: {'id': id},
      );

  Future<void> insertUser(String id, String owner, String branch) => db
      .into(db.users)
      .insert(
        UsersCompanion.insert(
          id: id,
          merchantId: owner,
          branchId: Value(branch),
          name: id,
          role: 'cashier',
          pinHash: 'unused-test-hash',
        ),
      );

  SyncRemoteUpdate revocation(String userId) => SyncRemoteUpdate(
    id: 'revoke-$userId',
    entityType: 'user',
    entityId: userId,
    action: 'revocation',
    data: const {'is_active': false},
    timestamp: DateTime.utc(2026, 11, 23),
  );

  group('SyncRepositoryImpl Tests', () {
    setUp(setUpRepository);
    tearDown(() async {
      connectivityService.dispose();
      await db.close();
    });

    test(
      'app configuration leaves the outbox intact without a cloud service',
      () async {
        await setupInjection(testDb: db);
        addTearDown(getIt.reset);
        await queueSale('local-sale', inBranch: branchId);
        final appRepository = getIt<SyncRepository>();

        final result = await appRepository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
          force: true,
        );

        expect(result.isSuccess, isFalse);
        expect(result.isConnected, isFalse);
        expect(result.errorMessage, 'خدمة المزامنة السحابية غير مهيأة.');
        final event =
            (await appRepository.watchOutboxEvents(merchantId).first).single;
        expect(event.status, SyncEventStatus.pending);
        expect(event.syncedAt, isNull);
      },
    );

    test('sync refreshes the licence and stores fresh credentials', () async {
      await queueSale('licence-sale', inBranch: branchId);
      final store = InMemoryDeviceLicenceStore();
      final token = licenceKey.sign(
        licencePayload(
          merchantId: merchantId,
          branchId: branchId,
          deviceId: 'device-1',
          writerId: 'writer-1',
          writerEpoch: 1,
        ),
      );
      final refreshing = _LicenceRefreshingClient(
        LicenceRefreshResult(licenceToken: token, deviceToken: 'fresh-token'),
      );
      final licenceRepository = SyncRepositoryImpl(
        db,
        refreshing,
        connectivityService,
        licenceStore: store,
        licenceVerifier: licenceKey.verifier,
      );

      final result = await licenceRepository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
        force: true,
      );

      expect(result.pushedCount, 1);
      expect(store.cached?.licenceToken, token);
      expect(store.cached?.deviceToken, 'fresh-token');
      expect(store.cached?.production, isTrue);
      expect(store.productionPinned, isTrue);
    });

    test(
      'a failed licence refresh still delivers the committed outbox',
      () async {
        await queueSale('recovery-sale', inBranch: branchId);
        final store = InMemoryDeviceLicenceStore();
        final failing = _LicenceRefreshingClient.failing(
          StateError('gateway down'),
        );
        final licenceRepository = SyncRepositoryImpl(
          db,
          failing,
          connectivityService,
          licenceStore: store,
          licenceVerifier: licenceKey.verifier,
        );

        final result = await licenceRepository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
          force: true,
        );

        expect(result.pushedCount, 1);
        expect(store.cached, isNull);
      },
    );

    test('a licence refresh rejects unsigned, wrong-device and owner licences '
        'while keeping the outbox flowing', () async {
      await queueSale('rejected-refresh', inBranch: branchId);
      final store = InMemoryDeviceLicenceStore();
      final validToken = licenceKey.sign(
        licencePayload(
          merchantId: merchantId,
          branchId: branchId,
          deviceId: 'device-1',
          writerId: 'writer-1',
          writerEpoch: 2,
        ),
      );
      await store.save(
        StoredDeviceCredentials(
          licenceToken: validToken,
          deviceToken: 'current-token',
          production: true,
        ),
      );

      final badTokens = <String>[
        // Unsigned/forged payload.
        '${base64Url.encode(utf8.encode(jsonEncode(licencePayload(merchantId: merchantId, branchId: branchId, deviceId: 'device-1'))))}.c2ln',
        // Signed by a different key.
        TestLicenceKey(seed: 'mbos-other-key').sign(
          licencePayload(
            merchantId: merchantId,
            branchId: branchId,
            deviceId: 'device-1',
            writerEpoch: 3,
          ),
        ),
        // Bound to another device.
        licenceKey.sign(
          licencePayload(
            merchantId: merchantId,
            branchId: branchId,
            deviceId: 'device-9',
            writerEpoch: 3,
          ),
        ),
        // Bound to another branch.
        licenceKey.sign(
          licencePayload(
            merchantId: merchantId,
            branchId: 'other-branch',
            deviceId: 'device-1',
            writerEpoch: 3,
          ),
        ),
        // Owner device cannot carry writer credentials.
        licenceKey.sign(
          licencePayload(
            merchantId: merchantId,
            branchId: branchId,
            deviceId: 'device-1',
            role: 'owner',
            writerId: null,
          ),
        ),
        // Lower epoch from a retired writer.
        licenceKey.sign(
          licencePayload(
            merchantId: merchantId,
            branchId: branchId,
            deviceId: 'device-1',
            writerId: 'writer-1',
            writerEpoch: 1,
          ),
        ),
        // Same epoch with a swapped writer identity.
        licenceKey.sign(
          licencePayload(
            merchantId: merchantId,
            branchId: branchId,
            deviceId: 'device-1',
            writerId: 'writer-2',
            writerEpoch: 2,
          ),
        ),
      ];

      for (final token in badTokens) {
        final refreshing = _LicenceRefreshingClient(
          LicenceRefreshResult(licenceToken: token, deviceToken: 'stale'),
        );
        final licenceRepository = SyncRepositoryImpl(
          db,
          refreshing,
          connectivityService,
          licenceStore: store,
          licenceVerifier: licenceKey.verifier,
        );
        final result = await licenceRepository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
          force: true,
        );
        expect(result.isSuccess, isTrue, reason: 'outbox must still flow');
        expect(store.cached?.licenceToken, validToken);
        expect(store.cached?.deviceToken, 'current-token');
      }
    });

    test('a higher writer epoch from the same writer is accepted', () async {
      final store = InMemoryDeviceLicenceStore();
      final first = licenceKey.sign(
        licencePayload(
          merchantId: merchantId,
          branchId: branchId,
          deviceId: 'device-1',
          writerId: 'writer-1',
          writerEpoch: 2,
        ),
      );
      final second = licenceKey.sign(
        licencePayload(
          merchantId: merchantId,
          branchId: branchId,
          deviceId: 'device-1',
          writerId: 'writer-1',
          writerEpoch: 3,
        ),
      );
      await store.save(
        StoredDeviceCredentials(
          licenceToken: first,
          deviceToken: 'current-token',
          production: true,
        ),
      );
      final licenceRepository = SyncRepositoryImpl(
        db,
        _LicenceRefreshingClient(
          LicenceRefreshResult(licenceToken: second, deviceToken: null),
        ),
        connectivityService,
        licenceStore: store,
        licenceVerifier: licenceKey.verifier,
      );

      await licenceRepository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
        force: true,
      );

      expect(store.cached?.licenceToken, second);
      expect(store.cached?.deviceToken, 'current-token');
    });

    test(
      'a branch session only sends events belonging to that branch',
      () async {
        await queueSale('branch-sale', inBranch: branchId);
        await queueSale('other-branch-sale', inBranch: 'other-branch');
        await queueSale('merchant-only-sale');

        final result = await repository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
          force: true,
        );

        expect(result.pushedCount, 1);
        expect(cloudClient.receivedEvents.single.entityId, 'branch-sale');
        expect(await repository.getPendingEventsCount(merchantId), 2);
        expect(
          await repository.getPendingEventsCount(
            merchantId,
            branchId: branchId,
          ),
          0,
        );
        expect(
          await repository
              .watchPendingEventsCount(merchantId, branchId: branchId)
              .first,
          0,
        );
        final branchEvents = await repository
            .watchOutboxEvents(merchantId, branchId: branchId)
            .first;
        expect(branchEvents.single.entityId, 'branch-sale');
      },
    );

    test('an omitted acknowledgement preserves the event for retry', () async {
      await queueSale('omitted');
      final incompleteClient = _ControlledCloudClient(
        (_) async => const SyncPushResult(),
      );
      final incompleteRepository = SyncRepositoryImpl(
        db,
        incompleteClient,
        connectivityService,
      );

      final result = await incompleteRepository.syncAll(merchantId: merchantId);

      expect(result.isSuccess, isFalse);
      expect(result.failedPushCount, 1);
      final event =
          (await repository.watchOutboxEvents(merchantId).first).single;
      expect(event.status, SyncEventStatus.pending);
      expect(event.syncedAt, isNull);
    });

    test(
      'acknowledgements for a different merchant cannot change the outbox',
      () async {
        await queueSale('ours');
        await repository.enqueueEvent(
          merchantId: 'other-merchant',
          entityType: 'sale',
          entityId: 'theirs',
          operation: 'insert',
          payload: {'id': 'theirs'},
        );
        final theirEvent =
            (await repository.watchOutboxEvents('other-merchant').first).single;
        final incorrectClient = _ControlledCloudClient(
          (events) async => SyncPushResult(
            successfulEventIds: [events.single.id, theirEvent.id],
          ),
        );
        final incorrectRepository = SyncRepositoryImpl(
          db,
          incorrectClient,
          connectivityService,
        );

        final result = await incorrectRepository.syncAll(
          merchantId: merchantId,
        );

        expect(result.isSuccess, isFalse);
        expect(await repository.getPendingEventsCount(merchantId), 1);
        expect(
          (await repository.watchOutboxEvents('other-merchant').first).single,
          theirEvent,
        );
      },
    );

    test('an overlapping call does not resend an in-flight event', () async {
      await queueSale('in-flight', inBranch: branchId);
      final started = Completer<void>();
      final acknowledge = Completer<void>();
      final sentSales = <String>[];
      final slowClient = _ControlledCloudClient((events) async {
        sentSales.add(events.single.entityId);
        if (!started.isCompleted) started.complete();
        await acknowledge.future;
        return SyncPushResult(successfulEventIds: [events.single.id]);
      });
      final slowRepository = SyncRepositoryImpl(
        db,
        slowClient,
        connectivityService,
      );

      final branchSync = slowRepository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
      );
      await started.future;
      await queueSale('queued-during-send', inBranch: branchId);
      final merchantSync = slowRepository.syncAll(merchantId: merchantId);
      try {
        expect(
          (await repository.watchOutboxEvents(merchantId).first)
              .singleWhere((event) => event.entityId == 'in-flight')
              .status,
          SyncEventStatus.pending,
        );
        expect(sentSales, ['in-flight']);
      } finally {
        acknowledge.complete();
        await Future.wait([branchSync, merchantSync]);
      }
      expect(sentSales, ['in-flight', 'queued-during-send']);
      expect(await repository.getPendingEventsCount(merchantId), 0);
    });

    test(
      'a lost response leaves the event eligible with its original identity',
      () async {
        await queueSale('response-lost');
        final attempts = <SyncEvent>[];
        final lostResponseClient = _ControlledCloudClient((events) async {
          attempts.add(events.single);
          if (attempts.length == 1) {
            throw StateError('lost response with internal details');
          }
          return SyncPushResult(successfulEventIds: [events.single.id]);
        });
        final retryingRepository = SyncRepositoryImpl(
          db,
          lostResponseClient,
          connectivityService,
        );

        final first = await retryingRepository.syncAll(merchantId: merchantId);
        expect(first.isSuccess, isFalse);
        expect(first.errorMessage, isNot(contains('internal details')));
        final second = await retryingRepository.syncAll(merchantId: merchantId);

        expect(second.pushedCount, 1);
        expect(attempts.last.id, attempts.first.id);
        expect(attempts.last.payload, attempts.first.payload);
      },
    );

    test(
      'a failed pull batch rolls back earlier updates and reports failure',
      () async {
        await insertUser('active-staff', merchantId, branchId);
        await queueSale('fully-acknowledged', inBranch: branchId);
        cloudClient.pendingRemoteUpdates.addAll([
          revocation('active-staff'),
          SyncRemoteUpdate(
            id: 'invalid-update',
            entityType: 'product',
            entityId: 'unneeded-product-id',
            action: 'upsert',
            data: const {'default_selling_price': 'wrong field type'},
            timestamp: DateTime.utc(2026, 11, 23),
          ),
        ]);

        final result = await repository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
        );

        expect(result.pushedCount, 1);
        expect(result.isSuccess, isFalse);
        expect(result.pulledCount, 0);
        expect((await db.select(db.users).getSingle()).isActive, isTrue);
        expect(await repository.getPendingEventsCount(merchantId), 0);
      },
    );

    test(
      'branch sync does not apply revocations outside its tenant or branch',
      () async {
        await insertUser('other-branch-staff', merchantId, 'other-branch');
        await insertUser('other-tenant-staff', 'other-merchant', branchId);
        await insertUser('assigned-staff', merchantId, branchId);
        cloudClient.pendingRemoteUpdates.addAll([
          revocation('other-branch-staff'),
          revocation('other-tenant-staff'),
          revocation('assigned-staff'),
        ]);

        final result = await repository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
        );

        expect(result.pulledCount, 1);
        final users = await db.select(db.users).get();
        expect(users.where((user) => !user.isActive).map((user) => user.id), [
          'assigned-staff',
        ]);
      },
    );

    test(
      'a pull in one branch does not skip an older update in another',
      () async {
        const anotherBranch = 'another-branch';
        await insertUser('branch-one-staff', merchantId, branchId);
        await insertUser('branch-two-staff', merchantId, anotherBranch);
        cloudClient.pendingRemoteUpdates.add(revocation('branch-one-staff'));
        await repository.syncAll(merchantId: merchantId, branchId: branchId);
        cloudClient.pendingRemoteUpdates
          ..clear()
          ..add(revocation('branch-two-staff'));

        final result = await repository.syncAll(
          merchantId: merchantId,
          branchId: anotherBranch,
        );

        expect(result.pulledCount, 1);
        expect(
          (await db.select(db.users).get()).every((user) => !user.isActive),
          isTrue,
        );
      },
    );

    test(
      'legacy sync keeps posting bundles pending even during forced sync',
      () async {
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

        final result = await repository.syncAll(
          merchantId: merchantId,
          force: true,
        );

        expect(result.pushedCount, 1);
        expect(cloudClient.receivedEvents.single.entityId, 'legacy-sale');
        final events = await repository.watchOutboxEvents(merchantId).first;
        expect(
          events
              .singleWhere((event) => event.entityType == 'posting_bundle')
              .status,
          SyncEventStatus.pending,
        );
        expect(await repository.getPendingEventsCount(merchantId), 1);
      },
    );

    test(
      'enqueueEvent successfully inserts pending event into outbox',
      () async {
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
      },
    );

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

    test(
      'syncAll pushes pending events and transitions them to synced',
      () async {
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

        final result = await repository.syncAll(
          merchantId: merchantId,
          branchId: branchId,
        );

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
      },
    );

    test(
      'syncAll handles partial push failure and updates retryCount',
      () async {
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

        final eventsBefore = await repository
            .watchOutboxEvents(merchantId)
            .first;
        final failEvent = eventsBefore.firstWhere(
          (e) => e.entityId == 'sale-fail',
        );

        cloudClient.failEventIds.add(failEvent.id);

        final result = await repository.syncAll(merchantId: merchantId);

        expect(result.pushedCount, equals(1));
        expect(result.failedPushCount, equals(1));

        final eventsAfter = await repository
            .watchOutboxEvents(merchantId)
            .first;
        final okEventAfter = eventsAfter.firstWhere(
          (e) => e.entityId == 'sale-ok',
        );
        final failEventAfter = eventsAfter.firstWhere(
          (e) => e.entityId == 'sale-fail',
        );

        expect(okEventAfter.status, equals(SyncEventStatus.synced));
        expect(
          failEventAfter.status,
          equals(SyncEventStatus.pending),
        ); // retryCount is 1 (< 5)
        expect(failEventAfter.retryCount, equals(1));
        expect(
          failEventAfter.lastError,
          'Item-specific cloud sync error: sale-fail',
        );
      },
    );

    test('syncAll marks event as failed when retryCount reaches 5', () async {
      await repository.enqueueEvent(
        merchantId: merchantId,
        entityType: 'sale',
        entityId: 'sale-retry5',
        operation: 'insert',
        payload: {'id': 'sale-retry5'},
      );

      final event =
          (await repository.watchOutboxEvents(merchantId).first).first;

      // Pre-set retry count to 4
      await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(event.id)))
          .write(const SyncOutboxCompanion(retryCount: Value(4)));

      cloudClient.failEventIds.add(event.id);

      final result = await repository.syncAll(merchantId: merchantId);

      expect(result.failedPushCount, equals(1));

      final updatedEvent =
          (await repository.watchOutboxEvents(merchantId).first).first;
      expect(updatedEvent.status, equals(SyncEventStatus.failed));
      expect(updatedEvent.retryCount, equals(5));
    });

    test(
      'retryFailedEvents resets failed events to pending with retryCount 0',
      () async {
        await repository.enqueueEvent(
          merchantId: merchantId,
          entityType: 'sale',
          entityId: 'sale-to-retry',
          operation: 'insert',
          payload: {'id': 'sale-to-retry'},
        );

        final event =
            (await repository.watchOutboxEvents(merchantId).first).first;

        await (db.update(
          db.syncOutbox,
        )..where((tbl) => tbl.id.equals(event.id))).write(
          const SyncOutboxCompanion(
            status: Value('failed'),
            retryCount: Value(5),
            lastError: Value('Permanent timeout'),
          ),
        );

        await repository.retryFailedEvents(merchantId);

        final resetEvent =
            (await repository.watchOutboxEvents(merchantId).first).first;
        expect(resetEvent.status, equals(SyncEventStatus.pending));
        expect(resetEvent.retryCount, equals(0));
      },
    );

    test('syncAll pulls and applies remote delta updates (user deactivation, product upsert, approval)', () async {
      final userId = uuid.v4();
      final unitId = uuid.v4();
      final productId = uuid.v4();
      final approvalId = uuid.v4();

      // Seed local unit
      await db
          .into(db.units)
          .insert(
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
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: userId,
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'كاشير 1',
              role: 'cashier',
              pinHash: 'hash123',
              isActive: const Value(true),
              createdAt: Value(DateTime.now()),
            ),
          );

      // Seed local product
      await db
          .into(db.products)
          .insert(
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
      await db
          .into(db.approvalRequests)
          .insert(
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
          data: {
            'status': 'approvedLocally',
            'decision_notes': 'موافق من المدير',
          },
          timestamp: DateTime.now(),
        ),
      ]);

      // Sync (with empty outbox)
      final result = await repository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(result.pulledCount, equals(3));

      // Verify user revoked locally
      final user = await (db.select(
        db.users,
      )..where((tbl) => tbl.id.equals(userId))).getSingle();
      expect(user.isActive, isFalse);

      // Verify product updated locally
      final product = await (db.select(
        db.products,
      )..where((tbl) => tbl.id.equals(productId))).getSingle();
      expect(product.name, equals('منتج محدث'));
      expect(product.defaultSellingPrice, equals(750));

      // Verify approval updated locally
      final approval = await (db.select(
        db.approvalRequests,
      )..where((tbl) => tbl.id.equals(approvalId))).getSingle();
      expect(approval.status, equals('approvedLocally'));
      expect(approval.reason, equals('موافق من المدير'));
    });
  });

  test(
    'a restarted session retries an abandoned event with its original ID',
    () async {
      final directory = await Directory.systemTemp.createTemp('mbos-sync-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('outbox.sqlite'));
      const eventId = 'persisted-event-id';
      final originalDb = AppDatabase.forTesting(NativeDatabase(file));
      try {
        await originalDb
            .into(originalDb.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: eventId,
                merchantId: merchantId,
                branchId: Value(branchId),
                entityType: 'sale',
                entityId: 'interrupted',
                operation: 'insert',
                payload: '{"id":"interrupted"}',
                status: const Value('syncing'),
                createdAt: DateTime.utc(2020),
              ),
            );
      } finally {
        await originalDb.close();
      }
      final restartedDb = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(restartedDb.close);
      final client = MockCloudSyncClient();
      final connectivity = ConnectivityService(autoStart: false);
      addTearDown(connectivity.dispose);
      final restarted = SyncRepositoryImpl(restartedDb, client, connectivity);

      final session = await restarted.syncAll(
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(session.pushedCount, 1);
      expect(client.receivedEvents.single.id, eventId);
      expect(client.receivedEvents.single.payload, {'id': 'interrupted'});
      expect(await restarted.getPendingEventsCount(merchantId), 0);
    },
  );

  group('pull cursor persistence', () {
    test(
      'the saved cursor resumes the next pull and persists per scope',
      () async {
        await setUpRepository();
        final afters = <String?>[];
        final recording = _RecordingPullClient(
          MockCloudSyncClient(),
          (after) => afters.add(after),
        )..nextCursors = <String?>['tok-1', 'tok-2'];

        final repo = SyncRepositoryImpl(db, recording, connectivityService);
        await queueSale('s1');

        await repo.syncAll(merchantId: merchantId);
        await repo.syncAll(merchantId: merchantId);
        expect(afters, [null, 'tok-1']);

        // A branch-scoped pull keeps its own cursor.
        await repo.syncAll(merchantId: merchantId, branchId: branchId);
        expect(afters.last, isNull);
      },
    );

    test('control and posting keep independent cursor scopes', () async {
      await setUpRepository();
      final recording = _RecordingPullClient(MockCloudSyncClient(), (_) {})
        ..nextCursors = <String?>['control-token'];

      final repo = SyncRepositoryImpl(db, recording, connectivityService);
      await repo.syncAll(merchantId: merchantId, branchId: branchId);

      final rows = await db.select(db.syncPullCursors).get();
      expect(rows.map((row) => row.scopeKey).toSet(), {
        'control:$branchId',
        'posting:$branchId',
      });
      expect(
        rows
            .firstWhere((row) => row.scopeKey == 'control:$branchId')
            .cursorToken,
        'control-token',
      );
    });

    test(
      'a posted sale pulled back does not mutate the ledger or fail',
      () async {
        await setUpRepository();
        final mock = MockCloudSyncClient()
          ..pendingRemoteUpdates.add(
            SyncRemoteUpdate(
              id: 'bundle-1',
              entityType: 'sale.checkout',
              entityId: 'tx-1',
              action: 'upsert',
              data: const {
                'effects': {
                  'sale': {'id': 'tx-1', 'total_amount': 100},
                },
              },
              timestamp: DateTime.utc(2026, 12, 12),
            ),
          );
        final recording = _RecordingPullClient(mock, (_) {})
          ..nextCursors = <String?>['control-token'];

        final repo = SyncRepositoryImpl(db, recording, connectivityService);
        final before = await db.select(db.sales).get();
        final session = await repo.syncAll(
          merchantId: merchantId,
          branchId: branchId,
        );

        expect(session.errorMessage, isNull);
        expect(await db.select(db.sales).get(), before);
        final rows = await db.select(db.syncPullCursors).get();
        expect(
          rows
              .firstWhere((row) => row.scopeKey == 'control:$branchId')
              .cursorToken,
          'control-token',
        );
      },
    );

    test('a failed pull application does not advance the cursor', () async {
      await setUpRepository();
      final afters = <String?>[];
      final recording = _RecordingPullClient(
        MockCloudSyncClient(),
        (after) => afters.add(after),
      )..poisonUpdates = true;

      final repo = SyncRepositoryImpl(db, recording, connectivityService);
      await queueSale('s1');
      final session = await repo.syncAll(merchantId: merchantId);
      expect(session.errorMessage, isNotNull);
      expect(afters, [null]);

      // The cursor never advanced, so the retry pulls from the same point.
      recording.poisonUpdates = false;
      recording.nextCursors = <String?>['tok-1'];
      await repo.syncAll(merchantId: merchantId);
      expect(afters.last, isNull);
    });
  });
}

class _RecordingPullClient implements CloudSyncClient {
  _RecordingPullClient(this._inner, this.onPull);

  final CloudSyncClient _inner;
  final void Function(String? after) onPull;
  List<String?> nextCursors = <String?>[];
  bool poisonUpdates = false;

  @override
  Future<bool> checkConnection() => _inner.checkConnection();

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) =>
      _inner.pushEvents(events);

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    if (scope == SyncScope.control) onPull(after);
    final inner = await _inner.pullDelta(
      merchantId: merchantId,
      branchId: branchId,
      after: after,
      scope: scope,
    );
    if (scope != SyncScope.control) return inner;
    if (poisonUpdates) {
      return SyncDelta(
        updates: [
          ...inner.updates,
          SyncRemoteUpdate(
            id: 'poison',
            entityType: 'unsupported',
            entityId: 'x',
            action: 'unsupported',
            data: const {},
            timestamp: DateTime(2026),
          ),
        ],
        nextCursor: nextCursors.isNotEmpty ? nextCursors.first : null,
      );
    }
    return SyncDelta(
      updates: inner.updates,
      nextCursor: nextCursors.isNotEmpty ? nextCursors.removeAt(0) : null,
    );
  }
}
