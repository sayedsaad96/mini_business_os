import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/canonical_json.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';

const _merchantId = 'merchant-roundtrip';
const _branchId = 'branch-roundtrip';
const _deviceId = 'device-roundtrip';
const _userId = 'user-roundtrip';
const _sessionId = 'session-roundtrip';

class _RoundtripAuthority implements PostingAuthority, CheckoutAuthorization {
  PostingContext get _context => const PostingContext(
    merchantId: _merchantId,
    branchId: _branchId,
    deviceId: _deviceId,
    writerEpoch: 1,
    actorId: _userId,
    sessionId: _sessionId,
  );

  @override
  String captureSession() => _sessionId;

  @override
  Future<PostingContext> resolve(
    PostingRequest request,
    String sessionId,
  ) async => _context;

  @override
  Future<void> authorize(
    PostingRequest request,
    PostingContext context,
  ) async {}

  @override
  void verifyCurrentSession(PostingContext context) {}

  @override
  Future<PostingContext> authorizeCheckout({
    required String merchantId,
    required String branchId,
    required String sessionId,
    String? cashierId,
    String? deviceId,
  }) async => _context;

  @override
  Future<bool> authorizeCheckoutRequest(
    PostingRequest request,
    PostingContext context,
  ) async => false;
}

class _EchoSyncClient implements CloudSyncClient, PostingBundleTransport {
  _EchoSyncClient({this.bundle});

  final Map<String, dynamic>? bundle;
  final List<SyncEvent> pushed = [];
  final List<String> attemptedIds = [];
  List<SyncRemoteUpdate> postingUpdates = const [];
  String? Function(SyncEvent event)? rejectEvent;
  bool failPush = false;
  bool echoPosting = true;

  @override
  bool get supportsPostingBundles => true;

  @override
  Future<bool> checkConnection() async => true;

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    attemptedIds.addAll(events.map((event) => event.id));
    if (failPush) throw Exception('connection lost after send');
    final reject = rejectEvent;
    if (reject != null) {
      final errors = <String, String>{};
      for (final event in events) {
        final code = reject(event);
        if (code != null) errors[event.id] = code;
      }
      if (errors.isNotEmpty) {
        return SyncPushResult(failedEventErrors: errors);
      }
    }
    pushed.addAll(events);
    return SyncPushResult(
      successfulEventIds: events.map((event) => event.id).toList(),
    );
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    if (scope == SyncScope.control) {
      return SyncDelta(updates: const [], nextCursor: after ?? 'control-1');
    }
    if (after == null && postingUpdates.isNotEmpty) {
      return SyncDelta(updates: postingUpdates, nextCursor: 'posting-1');
    }
    final pushedBundle = bundle;
    if (!echoPosting || pushedBundle == null || after != null) {
      return SyncDelta(updates: const [], nextCursor: after ?? 'posting-1');
    }
    return SyncDelta(
      updates: [
        SyncRemoteUpdate(
          id: pushedBundle['event_id'] as String,
          entityType: 'posting_bundle',
          entityId: pushedBundle['transaction_id'] as String,
          action: 'upsert',
          data: pushedBundle,
          timestamp: DateTime.utc(2026, 12, 12, 10),
        ),
      ],
      nextCursor: 'posting-1',
    );
  }
}

void main() {
  late AppDatabase db;
  late SaleRepositoryImpl sales;
  late ConnectivityService connectivity;

  Future<void> seed() async {
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: _merchantId,
            merchantCode: 'M-RT',
            businessName: 'متجر دائري',
            businessPreset: 'general_trade',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: _branchId,
            merchantId: _merchantId,
            branchCode: 'B-RT',
            name: 'فرع دائري',
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'unit-rt',
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: 'product-rt',
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            name: 'منتج دائري',
            baseUnitId: 'unit-rt',
            defaultSellingPrice: 10000,
            purchaseCost: 6000,
          ),
        );
    await db
        .into(db.stockLevels)
        .insert(
          StockLevelsCompanion.insert(
            id: 'stock-rt',
            merchantId: _merchantId,
            branchId: _branchId,
            productId: 'product-rt',
            currentQuantityValue: BigInt.from(10),
            quantityScale: const Value(1),
            averageCost: const Value(6000),
          ),
        );
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: 'customer-rt',
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            name: 'عميل دائري',
            creditLimit: const Value(100000),
          ),
        );
    await db
        .into(db.moneyAccounts)
        .insert(
          MoneyAccountsCompanion.insert(
            id: 'cash-rt',
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            name: 'درج دائري',
            type: 'cash',
            currentBalance: const Value(100000),
          ),
        );
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: _deviceId,
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            deviceName: 'جهاز دائري',
            platform: 'windows',
          ),
        );
    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: _userId,
            merchantId: _merchantId,
            branchId: const Value(_branchId),
            name: 'كاشير دائري',
            role: 'cashier',
            pinHash: 'test-hash',
          ),
        );
  }

  Future<String> checkout() async {
    final now = DateTime.utc(2026, 12, 12, 10);
    final sale = SaleInvoice(
      id: 'sale-roundtrip',
      merchantId: _merchantId,
      branchId: _branchId,
      invoiceNumber: 'INV-RT-1',
      customerId: 'customer-rt',
      subtotal: const Money(10000),
      discountAmount: Money.zero(),
      taxAmount: Money.zero(),
      totalAmount: const Money(10000),
      paidAmount: const Money(10000),
      remainingAmount: Money.zero(),
      paymentStatus: PaymentStatus.paid,
      createdAt: now,
      updatedAt: now,
    );
    final item = SaleItem(
      id: 'sale-item-rt',
      saleId: sale.id,
      productId: 'product-rt',
      productName: 'منتج دائري',
      unitId: 'unit-rt',
      unitName: 'قطعة',
      quantity: const Quantity(1),
      unitPrice: const Money(10000),
      totalPrice: const Money(10000),
      createdAt: now,
    );
    final payment = SalePayment(
      id: 'payment-rt',
      merchantId: _merchantId,
      branchId: _branchId,
      saleId: sale.id,
      moneyAccountId: 'cash-rt',
      amount: const Money(10000),
      paymentMethod: PaymentMethod.cash,
      createdAt: now,
    );
    return sales.checkoutSale(sale: sale, items: [item], payments: [payment]);
  }

  Future<List<Object?>> ledger() async => [
    await db.select(db.sales).get(),
    await db.select(db.saleItems).get(),
    await db.select(db.stockLevels).get(),
    await db.select(db.stockMovements).get(),
    await db.select(db.payments).get(),
    await db.select(db.moneyAccounts).get(),
    await db.select(db.moneyAccountMovements).get(),
    await db.select(db.customers).get(),
    await db.select(db.partyTransactions).get(),
    await db.select(db.issuedDocumentNumbers).get(),
    await db.select(db.documentCounters).get(),
    await db.select(db.postingReceipts).get(),
    await db.select(db.postingDeviceSequences).get(),
    await db.select(db.auditLogs).get(),
  ];

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    connectivity = ConnectivityService(autoStart: false);
    connectivity.setMockStatus(true);
    await seed();
    final authority = _RoundtripAuthority();
    sales = SaleRepositoryImpl(db, authority, PostingGateway(db, authority));
  });

  tearDown(() async {
    connectivity.dispose();
    await db.close();
  });

  test('a real gateway sale is pushed once and pulling it back never mutates '
      'the local ledger', () async {
    expect(await checkout(), 'sale-roundtrip');

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.entityType, postingBundleEntityType);
    expect(outbox.operation, 'insert');
    expect(outbox.version, 2);
    final bundle = jsonDecode(outbox.payload) as Map<String, dynamic>;
    expect(bundle['schema_version'], 2);
    expect(bundle['event_id'], outbox.id);
    expect(bundle['transaction_id'], 'sale-roundtrip');
    expect(bundle['device_id'], _deviceId);
    expect(bundle['writer_epoch'], 1);
    expect(bundle['device_sequence'], 1);
    expect(bundle['action'], saleCheckoutAction);
    expect(bundle['payload_hash'], bundleContentHash(bundle));
    expect((bundle['effects'] as Map)['sale'], isA<Map>());

    final before = await ledger();
    final client = _EchoSyncClient(bundle: bundle);
    final sync = SyncRepositoryImpl(db, client, connectivity);

    final session = await sync.syncAll(
      merchantId: _merchantId,
      branchId: _branchId,
    );

    expect(session.errorMessage, isNull);
    expect(session.pushedCount, 1);
    expect(session.failedPushCount, 0);
    // Posting history advances its cursor without being applied locally.
    expect(session.pulledCount, 0);
    expect(client.pushed.single.id, outbox.id);
    expect(
      client.pushed.single.payload['payload_hash'],
      bundle['payload_hash'],
    );
    final synced = await db.select(db.syncOutbox).getSingle();
    expect(synced.status, 'synced');
    expect(synced.syncedAt, isNotNull);
    expect(synced.lastError, isNull);
    expect(synced.payload, outbox.payload);
    expect(await ledger(), before);

    final cursors = await db.select(db.syncPullCursors).get();
    expect(
      {for (final row in cursors) row.scopeKey: row.cursorToken},
      {'control:$_branchId': 'control-1', 'posting:$_branchId': 'posting-1'},
    );

    final again = await sync.syncAll(
      merchantId: _merchantId,
      branchId: _branchId,
    );
    expect(again.errorMessage, isNull);
    expect(again.pushedCount, 0);
    expect(await ledger(), before);
    expect(client.pushed, hasLength(1));
  });

  test(
    'an interruption before posting keeps the same bundle for reconnect',
    () async {
      await checkout();
      final outbox = await db.select(db.syncOutbox).getSingle();
      final client = _EchoSyncClient();
      final sync = SyncRepositoryImpl(db, client, connectivity);
      connectivity.setMockStatus(false);

      final offline = await sync.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      expect(offline.isConnected, isFalse);
      expect(offline.errorMessage, isNotNull);
      expect(client.attemptedIds, isEmpty);
      final pending = await db.select(db.syncOutbox).getSingle();
      expect(pending.status, 'pending');
      expect(pending.payload, outbox.payload);

      connectivity.setMockStatus(true);
      final recovered = await sync.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      expect(recovered.errorMessage, isNull);
      expect(recovered.pushedCount, 1);
      expect(client.attemptedIds, [outbox.id]);
      expect(client.pushed.single.id, outbox.id);
      expect((await db.select(db.syncOutbox).getSingle()).status, 'synced');
    },
  );

  test(
    'a lost acknowledgement keeps the same bundle identity for retry',
    () async {
      await checkout();
      final outbox = await db.select(db.syncOutbox).getSingle();
      final client = _EchoSyncClient(bundle: null)..failPush = true;
      final sync = SyncRepositoryImpl(db, client, connectivity);

      final lost = await sync.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      expect(lost.errorMessage, isNotNull);
      expect(lost.failedPushCount, 1);
      final pending = await db.select(db.syncOutbox).getSingle();
      expect(pending.status, 'pending');
      expect(pending.lastError, isNotNull);

      client.failPush = false;
      final retried = await sync.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      expect(retried.errorMessage, isNull);
      expect(retried.pushedCount, 1);
      expect(client.attemptedIds, [outbox.id, outbox.id]);
      expect(client.pushed.single.id, outbox.id);
      expect((await db.select(db.syncOutbox).getSingle()).status, 'synced');
    },
  );

  test(
    'unsupported versions fail permanently while gaps stay retryable',
    () async {
      Future<void> queue(String id, int version) => db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: id,
              merchantId: _merchantId,
              branchId: const Value(_branchId),
              entityType: postingBundleEntityType,
              entityId: 'tx-$id',
              operation: 'insert',
              payload: jsonEncode({
                'schema_version': version,
                'event_id': id,
                'transaction_id': 'tx-$id',
                'merchant_id': _merchantId,
                'branch_id': _branchId,
                'device_id': _deviceId,
                'writer_epoch': 1,
                'device_sequence': 1,
                'payload_hash': 'hash-$id',
              }),
              version: const Value(2),
              createdAt: DateTime.utc(2026, 12, 12),
            ),
          );

      await queue('unsupported', 3);
      await queue('gap', 2);

      final client = _EchoSyncClient()
        ..rejectEvent = (event) => event.id == 'unsupported'
            ? 'unsupported_schema_version: v3'
            : 'sequence_gap: expected device_sequence 1';
      final sync = SyncRepositoryImpl(db, client, connectivity);
      await sync.syncAll(merchantId: _merchantId, branchId: _branchId);

      final unsupported = await (db.select(
        db.syncOutbox,
      )..where((row) => row.id.equals('unsupported'))).getSingle();
      expect(unsupported.status, 'failed');
      expect(unsupported.retryCount, 1);
      expect(unsupported.lastError, contains('unsupported_schema_version'));

      final gap = await (db.select(
        db.syncOutbox,
      )..where((row) => row.id.equals('gap'))).getSingle();
      expect(gap.status, 'pending');
      expect(gap.retryCount, 1);
    },
  );

  test(
    'an out-of-order posting page advances only the posting cursor',
    () async {
      await checkout();
      final before = await ledger();
      final client = _EchoSyncClient()
        ..echoPosting = false
        ..postingUpdates = [
          SyncRemoteUpdate(
            id: 'later-bundle',
            entityType: 'posting_bundle',
            entityId: 'tx-later',
            action: 'upsert',
            data: const {'device_sequence': 5},
            timestamp: DateTime.utc(2026, 12, 12),
          ),
          SyncRemoteUpdate(
            id: 'legacy-sale',
            entityType: 'sale',
            entityId: 'tx-legacy',
            action: 'insert',
            data: const {'id': 'tx-legacy'},
            timestamp: DateTime.utc(2026, 12, 12),
          ),
        ];
      final sync = SyncRepositoryImpl(db, client, connectivity);

      final session = await sync.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
      );

      expect(session.errorMessage, isNull);
      expect(session.pulledCount, 0);
      expect(await ledger(), before);
      final posting = await (db.select(
        db.syncPullCursors,
      )..where((row) => row.scopeKey.equals('posting:$_branchId'))).getSingle();
      expect(posting.cursorToken, 'posting-1');
    },
  );
}
