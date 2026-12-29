import 'dart:convert';
import 'dart:io';

import 'package:mini_business_os/core/money/money.dart';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/canonical_json.dart';
import 'package:mini_business_os/core/posting/legacy_bundle.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/owner/data/branch_totals.dart';
import 'package:mini_business_os/features/shifts/data/repositories/shift_repository_impl.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/device_sync_status.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';

const _merchant = 'merchant-transport';
const _branch = 'branch-transport';
const _device = 'device-transport';

class _Authority implements PostingAuthority {
  @override
  String captureSession() => 'session';
  @override
  Future<PostingContext> resolve(
    PostingRequest request,
    String sessionId,
  ) async => const PostingContext(
    merchantId: _merchant,
    branchId: _branch,
    deviceId: _device,
    writerEpoch: 1,
    actorId: 'owner',
    sessionId: 'session',
  );
  @override
  Future<void> authorize(
    PostingRequest request,
    PostingContext context,
  ) async {}
  @override
  void verifyCurrentSession(PostingContext context) {}
}

/// Stands in for the gateway and `sync.push_bundle`: bundles only, event
/// identity bound to the payload hash, gapless device sequences per epoch,
/// and an identical retry acknowledged as a duplicate.
class _BundleServer
    implements
        CloudSyncClient,
        PostingBundleTransport,
        RecoveryTransport,
        BranchTotalsTransport,
        DeviceStatusClient {
  final snapshots = <Map<String, dynamic>>[];
  @override
  bool get supportsBranchTotals => true;
  @override
  Future<void> publishBranchTotals(Map<String, dynamic> snapshot) async {
    snapshots.add(snapshot);
  }

  bool online = true;

  /// Device status as the server reports it; null hides the endpoint.
  DeviceSyncStatus? status;

  /// Commits the batch server-side, then drops the response.
  bool loseNextAcknowledgement = false;
  final accepted = <String, Map<String, dynamic>>{};
  final pushes = <List<SyncEvent>>[];
  final recoveryPushes = <List<SyncEvent>>[];
  final rejected = <String, String>{};
  final _lastSequence = <String, int>{};

  @override
  bool get supportsPostingBundles => true;
  @override
  Future<bool> checkConnection() async => online;
  @override
  Future<DeviceSyncStatus?> fetchDeviceStatus() async => status;

  SyncPushResult _ingest(List<SyncEvent> events) {
    final acknowledged = <String>[];
    final failed = <String, String>{};
    for (final event in events) {
      final payload = event.payload;
      String refuse(String error) {
        rejected[event.id] = error;
        return error;
      }

      if (event.entityType != postingBundleEntityType) {
        failed[event.id] = refuse('legacy sync events are not accepted');
        continue;
      }
      if (payload['event_id'] != event.id) {
        failed[event.id] = refuse('event_id_mismatch');
        continue;
      }
      if (payload['merchant_id'] != event.merchantId ||
          payload['branch_id'] != event.branchId ||
          payload['device_id'] != _device) {
        failed[event.id] = refuse('scope_mismatch');
        continue;
      }
      final unsigned = Map<String, Object?>.from(payload)
        ..remove('payload_hash');
      if (payload['payload_hash'] != bundleContentHash(unsigned)) {
        failed[event.id] = refuse('payload_hash_mismatch');
        continue;
      }
      final epochKey = '${payload['device_id']}:${payload['writer_epoch']}';
      final sequence = (payload['device_sequence'] as num).toInt();
      final prior = accepted[event.id];
      if (prior == null) {
        final expected = (_lastSequence[epochKey] ?? 0) + 1;
        if (sequence > expected) {
          failed[event.id] = refuse('sequence_gap');
          continue;
        }
        if (sequence < expected) {
          failed[event.id] = refuse('sequence_conflict');
          continue;
        }
        _lastSequence[epochKey] = sequence;
        accepted[event.id] = payload;
      } else if (prior['payload_hash'] != payload['payload_hash']) {
        failed[event.id] = refuse('event_identity_conflict');
        continue;
      }
      acknowledged.add(event.id);
    }
    return SyncPushResult(
      successfulEventIds: acknowledged,
      failedEventErrors: failed,
    );
  }

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    pushes.add(events);
    final result = _ingest(events);
    if (loseNextAcknowledgement) {
      loseNextAcknowledgement = false;
      throw const SocketException('response lost after the server committed');
    }
    return result;
  }

  @override
  Future<SyncPushResult> pushRecoveryEvents(List<SyncEvent> events) async {
    recoveryPushes.add(events);
    return _ingest(events);
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async => SyncDelta(updates: const [], nextCursor: null);
}

/// A server from before posting bundles existed.
class _LegacyServer implements CloudSyncClient {
  final received = <SyncEvent>[];
  @override
  Future<bool> checkConnection() async => true;
  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    received.addAll(events);
    return SyncPushResult(successfulEventIds: events.map((e) => e.id).toList());
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async => SyncDelta(updates: const [], nextCursor: null);
}

void main() {
  late AppDatabase db;
  late _BundleServer server;
  late ConnectivityService connectivity;
  late SyncRepositoryImpl sync;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    server = _BundleServer();
    connectivity = ConnectivityService(autoStart: false)..setMockStatus(true);
    addTearDown(connectivity.dispose);
    sync = SyncRepositoryImpl(db, server, connectivity);
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: _merchant,
            merchantCode: 'M',
            businessName: 'Shop',
            businessPreset: 'general_trade',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: _branch,
            merchantId: _merchant,
            branchCode: 'B',
            name: 'Branch',
          ),
        );
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: _device,
            merchantId: _merchant,
            branchId: const Value(_branch),
            deviceName: 'Register',
            platform: 'windows',
          ),
        );
    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: 'owner',
            merchantId: _merchant,
            branchId: const Value(_branch),
            name: 'Owner',
            role: 'owner',
            pinHash: 'hash',
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'piece',
            merchantId: _merchant,
            branchId: const Value(_branch),
            name: 'Piece',
            symbol: 'pc',
            scale: const Value(1),
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: 'fabric',
            merchantId: _merchant,
            branchId: const Value(_branch),
            name: 'Blue silk',
            baseUnitId: 'piece',
            defaultSellingPrice: 15000,
            purchaseCost: 9000,
            trackStock: const Value(true),
          ),
        );
    await db
        .into(db.stockLevels)
        .insert(
          StockLevelsCompanion.insert(
            id: 'level',
            merchantId: _merchant,
            branchId: _branch,
            productId: 'fabric',
            currentQuantityValue: BigInt.from(40),
            quantityScale: const Value(1),
            averageCost: const Value(9000),
          ),
        );
  });

  tearDown(() async => db.close());

  /// Queue rows in a stable order. Creation time is stored per second, so it
  /// cannot order rows written in quick succession; delivery order is
  /// asserted on what the server received, never on this list.
  Future<List<SyncOutboxEntry>> queue() async {
    final rows = await db.select(db.syncOutbox).get();
    rows.sort((a, b) => a.id.compareTo(b.id));
    return rows;
  }

  Future<SyncOutboxEntry> rowFor(String entityId) async =>
      (await db.select(db.syncOutbox).get()).singleWhere(
        (row) => row.entityId == entityId,
      );

  /// A customer, a supplier, a stock adjustment and damage, each committed by
  /// its real repository, beside one posting-gateway bundle.
  Future<void> commitMixedWorkload() async {
    await PostingGateway(db, _Authority()).post(
      const PostingRequest(
        transactionId: 'sale-1',
        action: 'sale.checkout',
        payloadHash: 'h',
      ),
      (_) async => const PostingCommit(
        effects: {
          'sale': {'id': 'sale-1'},
        },
      ),
    );
    final parties = PartyRepositoryImpl(db);
    await parties.saveCustomer(
      Customer(
        id: 'cust-1',
        merchantId: _merchant,
        branchId: _branch,
        name: 'نور',
      ),
    );
    await parties.saveSupplier(
      Supplier(
        id: 'sup-1',
        merchantId: _merchant,
        branchId: _branch,
        name: 'مورد الأقمشة',
      ),
    );
    final inventory = InventoryRepositoryImpl(db);
    await inventory.adjustStock(
      branchId: _branch,
      productId: 'fabric',
      actualQuantity: const Quantity(35),
      reason: 'physical count',
      userId: 'owner',
    );
    await inventory.recordDamage(
      branchId: _branch,
      productId: 'fabric',
      damagedQuantity: const Quantity(2),
      reason: 'torn bolt',
      userId: 'owner',
    );
  }

  test(
    'legacy party insertion carries the immutable opening transaction',
    () async {
      await PartyRepositoryImpl(db).saveCustomer(
        Customer(
          id: 'old-c',
          merchantId: _merchant,
          branchId: _branch,
          name: 'Test',
          openingBalance: const Money(175),
        ),
      );
      final entry = await db.select(db.partyTransactions).getSingle();
      final result = await sync.syncAll(
        merchantId: _merchant,
        branchId: _branch,
      );
      expect(result.errorMessage, isNull);
      final payload = jsonDecode((await rowFor('old-c')).payload);
      expect(payload['effects']['record']['opening_balance'], 175);
      expect(payload['effects']['record']['party_transaction']['id'], entry.id);
    },
  );

  const mixedTypes = [
    postingBundleEntityType,
    'customer',
    'supplier',
    'stock_movement',
    'stock_movement',
  ];

  test('every outbox type has one declared bundle action', () {
    for (final entry in legacyBundleActions.entries) {
      expect(legacyBundleAction(entry.key, 'insert'), entry.value);
      expect(legacyBundleAction(entry.key, 'update'), entry.value);
    }
    expect(legacyBundleAction('customer', 'insert'), 'customer.save');
    expect(legacyBundleAction('supplier', 'update'), 'supplier.save');
    expect(
      legacyBundleAction('stock_movement', 'insert'),
      'stock.movement.record',
    );
    expect(legacyBundleAction('expense', 'reverse'), 'expense.legacy_record');
    // A type this build never saw still travels instead of being dropped.
    expect(
      legacyBundleAction('Loyalty Card', 'upsert'),
      'legacy.loyalty_card.upsert',
    );
    expect(legacyBundleAction('loyalty', ''), 'legacy.loyalty');
  });

  test(
    'a carried row keeps its identity and verifies like a gateway bundle',
    () {
      const legacy = '{"id":"cust-1","branchId":"$_branch","name":"نور"}';
      final bundle = legacyPostingBundle(
        eventId: 'ev-1',
        merchantId: _merchant,
        branchId: _branch,
        deviceId: _device,
        writerEpoch: 3,
        deviceSequence: 7,
        actorId: 'owner',
        entityType: 'customer',
        entityId: 'cust-1',
        operation: 'insert',
        legacyPayload: legacy,
        effectiveAt: DateTime.utc(2026, 12, 20),
        recordedAt: DateTime.utc(2026, 12, 26),
      );
      final sealed =
          jsonDecode(sealedBundlePayload(bundle)) as Map<String, dynamic>;
      final signed = Map<String, Object?>.from(sealed);
      final hash = signed.remove('payload_hash');
      expect(hash, bundleContentHash(signed));
      expect(sealed['event_id'], 'ev-1');
      expect(sealed['schema_version'], 2);
      expect(sealed['action'], 'customer.save');
      expect(sealed['transaction_id'], 'customer:insert:cust-1');
      expect(sealed['request_hash'], hasLength(64));
      final effects = sealed['effects'] as Map<String, dynamic>;
      expect(effects['entity_type'], 'customer');
      expect(effects['entity_id'], 'cust-1');
      expect(effects['record'], jsonDecode(legacy));
      // The wire form is the canonical form the server re-hashes.
      expect(sealedBundlePayload(bundle), canonicalJson(sealed));
      expect(bundleDeviceSequence(sealedBundlePayload(bundle)), 7);
      expect(bundleDeviceSequence('{"document":"legacy"}'), isNull);
    },
  );

  test('a disconnected queue is migrated once and delivered exactly once after a lost acknowledgement', () async {
    await commitMixedWorkload();
    final before = await queue();
    expect(before.map((row) => row.entityType), unorderedEquals(mixedTypes));

    final now = DateTime.now().toUtc();
    server.status = DeviceSyncStatus(
      merchantId: _merchant,
      branchId: _branch,
      deviceId: _device,
      deviceRole: 'writer',
      deviceStatus: 'active',
      writerId: 'writer',
      writerEpoch: 1,
      writerEpochStatus: 'active',
      subscriptionStatus: 'active',
      validUntil: now,
      offlineGraceUntil: now,
      policyVersion: 1,
      serverTime: now,
      lastSyncAt: now,
      lastSequence: 0,
      recoveryAllowed: false,
    );
    sync = SyncRepositoryImpl(
      db,
      server,
      connectivity,
      branchTotals: (status) => buildBranchTotals(
        db,
        ShiftRepositoryImpl.forTesting(db),
        status,
      ),
    );

    // Offline: nothing is migrated, nothing is lost.
    server.online = false;
    final offline = await sync.syncAll(
      merchantId: _merchant,
      branchId: _branch,
    );
    expect(offline.isConnected, isFalse);
    expect(server.pushes, isEmpty);
    expect(
      (await queue()).map((row) => row.entityType),
      unorderedEquals(mixedTypes),
    );

    // Reconnected: the server commits, then the first acknowledgement is lost.
    server.online = true;
    server.loseNextAcknowledgement = true;
    final lost = await sync.syncAll(merchantId: _merchant, branchId: _branch);
    expect(lost.errorMessage, isNotNull);
    expect(server.snapshots, isEmpty);
    expect(server.accepted, hasLength(5));
    expect(server.rejected, isEmpty);
    final carried = await queue();
    // Same event ids, now sealed bundles with fixed sequences, still pending.
    expect(carried.map((row) => row.id), before.map((row) => row.id));
    expect(
      carried.map((row) => row.entityType),
      everyElement(postingBundleEntityType),
    );
    expect(carried.map((row) => row.status), everyElement('pending'));
    expect(
      carried.map((row) => bundleDeviceSequence(row.payload)),
      unorderedEquals([1, 2, 3, 4, 5]),
    );
    // Delivery follows device sequence, so the server never sees a gap.
    expect(
      server.pushes.first.map((event) => event.payload['device_sequence']),
      [1, 2, 3, 4, 5],
    );
    final customer = await rowFor('cust-1');
    final customerBundle = jsonDecode(customer.payload) as Map<String, dynamic>;
    expect(customerBundle['action'], 'customer.save');
    expect(
      ((customerBundle['effects'] as Map)['record'] as Map)['name'],
      'نور',
    );

    // Retrying re-sends identical bundles: every one is acknowledged once.
    final retried = await sync.syncAll(
      merchantId: _merchant,
      branchId: _branch,
    );
    expect(retried.errorMessage, isNull);
    expect(retried.pushedCount, 5);
    expect(server.snapshots.single['sequence'], 5);
    expect(server.snapshots.single['branch_id'], _branch);
    expect(retried.failedPushCount, 0);
    expect(server.pushes, hasLength(2));
    expect(server.accepted, hasLength(5));
    expect(server.rejected, isEmpty);
    final after = await queue();
    expect(after.map((row) => row.id), before.map((row) => row.id));
    expect(after.map((row) => row.status), everyElement('synced'));
    expect(
      after.every((row) => row.retryCount == 0 && row.lastError == null),
      isTrue,
    );
    final actions = server.accepted.values.map((b) => b['action']).toList();
    expect(
      actions,
      unorderedEquals([
        'sale.checkout',
        'customer.save',
        'supplier.save',
        'stock.movement.record',
        'stock.movement.record',
      ]),
    );
  });

  test(
    'rows queued in the same second as a bundle are delivered after it',
    () async {
      // Legacy rows first, then a gateway bundle, all within one second: the
      // carried rows receive later sequences and must not overtake the bundle.
      await PartyRepositoryImpl(db).saveCustomer(
        Customer(
          id: 'cust-1',
          merchantId: _merchant,
          branchId: _branch,
          name: 'نور',
        ),
      );
      await PartyRepositoryImpl(db).saveSupplier(
        Supplier(
          id: 'sup-1',
          merchantId: _merchant,
          branchId: _branch,
          name: 'مورد',
        ),
      );
      await PostingGateway(db, _Authority()).post(
        const PostingRequest(
          transactionId: 'sale-1',
          action: 'sale.checkout',
          payloadHash: 'h',
        ),
        (_) async => const PostingCommit(
          effects: {
            'sale': {'id': 'sale-1'},
          },
        ),
      );
      final result = await sync.syncAll(
        merchantId: _merchant,
        branchId: _branch,
      );
      expect(result.errorMessage, isNull);
      expect(server.rejected, isEmpty);
      final pushed = server.pushes.single;
      expect(pushed.first.entityId, 'sale-1');
      expect(pushed.map((event) => event.payload['device_sequence']), [
        1,
        2,
        3,
      ]);
      expect(pushed.skip(1).map((event) => event.payload['action']), [
        'customer.save',
        'supplier.save',
      ]);
    },
  );

  test('rows the bundle-only server had already rejected are migrated and delivered', () async {
    await commitMixedWorkload();
    await (db.update(
      db.syncOutbox,
    )..where((row) => row.entityType.equals('customer'))).write(
      const SyncOutboxCompanion(
        status: Value('failed'),
        retryCount: Value(5),
        lastError: Value(
          'legacy sync events are not accepted; posting bundles required',
        ),
      ),
    );
    final result = await sync.syncAll(merchantId: _merchant, branchId: _branch);
    expect(result.errorMessage, isNull);
    expect(server.accepted, hasLength(5));
    expect(server.rejected, isEmpty);
    final customer = await rowFor('cust-1');
    expect(customer.status, 'synced');
    expect(customer.retryCount, 0);
    expect(customer.lastError, isNull);
  });

  test('a non-bundle server keeps receiving legacy rows unchanged', () async {
    await PartyRepositoryImpl(db).saveCustomer(
      Customer(
        id: 'cust-1',
        merchantId: _merchant,
        branchId: _branch,
        name: 'نور',
      ),
    );
    final legacyServer = _LegacyServer();
    final repository = SyncRepositoryImpl(db, legacyServer, connectivity);
    final result = await repository.syncAll(
      merchantId: _merchant,
      branchId: _branch,
    );
    expect(result.errorMessage, isNull);
    expect(legacyServer.received.single.entityType, 'customer');
    expect(legacyServer.received.single.id, (await rowFor('cust-1')).id);
  });

  test(
    'a retired writer carries its queued rows through recovery intake',
    () async {
      await commitMixedWorkload();
      final now = DateTime.now().toUtc();
      server.status = DeviceSyncStatus(
        merchantId: _merchant,
        branchId: _branch,
        deviceId: _device,
        deviceRole: 'writer',
        deviceStatus: 'replaced',
        writerId: 'writer',
        writerEpoch: 1,
        writerEpochStatus: 'retired',
        subscriptionStatus: 'active',
        validUntil: now,
        offlineGraceUntil: now,
        policyVersion: 1,
        serverTime: now,
        lastSyncAt: now,
        lastSequence: 1,
        recoveryAllowed: true,
      );
      final result = await sync.syncAll(
        merchantId: _merchant,
        branchId: _branch,
      );
      expect(result.errorMessage, isNull);
      expect(server.pushes, isEmpty);
      expect(server.recoveryPushes, isNotEmpty);
      expect(
        server.recoveryPushes
            .expand((batch) => batch)
            .every((event) => event.entityType == postingBundleEntityType),
        isTrue,
      );
      expect(server.accepted, hasLength(5));
      expect(server.rejected, isEmpty);
    },
  );

  test(
    'an unresolved device leaves the queue untouched and reports why',
    () async {
      await commitMixedWorkload();
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'second',
              merchantId: _merchant,
              branchId: const Value(_branch),
              deviceName: 'Second',
              platform: 'windows',
            ),
          );
      final result = await sync.syncAll(
        merchantId: _merchant,
        branchId: _branch,
      );
      expect(result.errorMessage, isNotNull);
      expect(server.pushes, isEmpty);
      final rows = await queue();
      expect(
        rows.where((row) => row.entityType != postingBundleEntityType),
        hasLength(4),
      );
      expect(rows.map((row) => row.status), everyElement('pending'));
      // No device sequence was issued for rows that were not migrated.
      expect(
        (await db.select(db.postingDeviceSequences).getSingle()).lastSequence,
        1,
      );
    },
  );
}
