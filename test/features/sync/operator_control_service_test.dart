import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/data/services/operator_control_cache.dart';
import 'package:mini_business_os/features/sync/data/services/operator_control_service_impl.dart';
import 'package:mini_business_os/features/sync/domain/models/operator_control_models.dart';
import 'package:mini_business_os/features/sync/domain/services/operator_control_client.dart';

import '../../support/mock_cloud_sync_client.dart';

class _ControlClient extends MockCloudSyncClient
    implements OperatorControlClient {
  bool messages = true;
  bool errors = true;
  bool flags = true;
  bool telemetry = true;
  List<OperatorMessage> serverMessages = [];
  Map<String, bool> serverFlags = {};
  final sentErrors = <SanitizedErrorReport>[];
  final sentEvents = <TelemetryEvent>[];
  int flagReads = 0;
  int messageReads = 0;

  /// Thrown by every error submission while set: the server is unreachable.
  Object? errorOutage;

  /// The server refuses these reports instead of accepting them.
  bool rejectErrors = false;

  @override
  bool get supportsOperatorMessages => messages;
  @override
  bool get supportsErrorReporting => errors;
  @override
  bool get supportsFeatureFlags => flags;
  @override
  bool get supportsTelemetry => telemetry;

  @override
  Future<List<OperatorMessage>> fetchOperatorMessages() async {
    messageReads++;
    return List.of(serverMessages);
  }

  @override
  Future<FeatureFlagSet> fetchFeatureFlags() async {
    flagReads++;
    return FeatureFlagSet(Map.of(serverFlags));
  }

  @override
  Future<bool> submitSanitizedError(SanitizedErrorReport report) async {
    final outage = errorOutage;
    if (outage != null) throw outage;
    if (rejectErrors) return false;
    sentErrors.add(report);
    return true;
  }

  @override
  Future<bool> submitTelemetryEvent(TelemetryEvent event) async {
    sentEvents.add(event);
    return true;
  }
}

OperatorMessage _message(
  String id, {
  required DateTime now,
  Duration lifetime = const Duration(hours: 2),
}) => OperatorMessage(
  id: id,
  title: 'تحديث مجدول $id',
  body: 'سيتم التحديث الساعة 2 صباحاً',
  severity: 'info',
  expiresAt: now.add(lifetime),
  targetScope: 'branch',
);

void main() {
  late AppDatabase db;
  late _ControlClient client;
  var now = DateTime.utc(2026, 12, 26, 10);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    client = _ControlClient();
  });

  tearDown(() => db.close());

  OperatorControlServiceImpl service({bool online = true}) =>
      OperatorControlServiceImpl(
        db,
        client: online ? client : null,
        now: () => now,
        appVersion: '1.0.0',
        platform: 'windows',
      );

  Future<void> settle(OperatorControlServiceImpl target) async {
    await target.idle;
    // A send that failed queues the next attempt behind the first drain.
    await target.idle;
  }

  test('a refresh stores the branch messages and flags', () async {
    client.serverMessages = [
      _message('live', now: now),
      _message('expired', now: now, lifetime: const Duration(hours: -1)),
    ];
    client.serverFlags = {'new_pos': true, 'promo_banner': false};

    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');

    expect((await target.activeMessages()).map((m) => m.id), ['live']);
    expect(await target.isEnabled('new_pos'), isTrue);
    expect(await target.isEnabled('promo_banner'), isFalse);
    expect(await target.isEnabled('never_set', defaultValue: true), isTrue);
    expect(client.flagReads, 1);
    expect(client.messageReads, 1);
  });

  test('messages and flags keep working without a network', () async {
    client.serverMessages = [_message('live', now: now)];
    client.serverFlags = {'new_pos': true};
    await service().refresh(merchantId: 'merchant-1', branchId: 'branch-1');

    // A new process on an unprovisioned or offline device reads the device.
    final offline = service(online: false);
    expect((await offline.activeMessages()).map((m) => m.id), ['live']);
    expect(await offline.isEnabled('new_pos'), isTrue);
    expect(client.messageReads, 1);

    // A server that stops answering mid-session keeps the last values.
    client.flags = false;
    client.messages = false;
    await service().refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(await service().isEnabled('new_pos'), isTrue);
    expect((await service().activeMessages()).map((m) => m.id), ['live']);
  });

  test('a message expires and a dismissed one stays hidden', () async {
    client.serverMessages = [_message('live', now: now)];
    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(await target.activeMessages(), hasLength(1));

    // Expiry needs no new sync.
    now = now.add(const Duration(hours: 3));
    expect(await target.activeMessages(), isEmpty);

    now = DateTime.utc(2026, 12, 26, 10);
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    var changes = 0;
    final subscription = target.changes.listen((_) => changes++);
    await target.dismissMessage('live');
    expect(await target.activeMessages(), isEmpty);
    expect(changes, 1);
    await subscription.cancel();

    // The dismissal survives a restart while the message is still live.
    expect(await service().activeMessages(), isEmpty);

    // A message the operator withdrew and sent again is shown again.
    client.serverMessages = [];
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    client.serverMessages = [
      _message('live', now: now),
      _message('fresh', now: now),
    ];
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect((await target.activeMessages()).map((m) => m.id), ['live', 'fresh']);
  });

  test('a failing read never throws out of refresh', () async {
    client.flags = true;
    // A client without messages support keeps the previous messages.
    client.messages = false;
    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(await target.activeMessages(), isEmpty);
  });

  test('error reports are scrubbed, queued offline and sent once', () async {
    client.errors = false;
    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');

    await target.reportError(
      Exception('pin=7416 for customer 01012345678'),
      StackTrace.current,
      severity: 'high',
    );
    final queued = await OperatorControlCache(db).loadErrorReports();
    expect(queued, hasLength(1));
    expect(queued.single.message, isNot(contains('7416')));
    expect(queued.single.message, isNot(contains('01012345678')));
    expect(queued.single.appVersion, '1.0.0');
    expect(queued.single.platform, 'windows');
    expect(queued.single.severity, 'high');
    expect(client.sentErrors, isEmpty);

    // The same failure reported again is not queued twice.
    await target.reportError(
      Exception('pin=7416 for customer 01012345678'),
      StackTrace.current,
    );
    expect(await OperatorControlCache(db).loadErrorReports(), hasLength(1));

    // The server comes back with the next session.
    client.errors = true;
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(client.sentErrors, hasLength(1));
    expect(client.sentErrors.single.fingerprintHash, hasLength(64));
    expect(
      client.sentErrors.single.toSanitizedJson()['message_sanitized'],
      isNot(contains('7416')),
    );
    expect(await OperatorControlCache(db).loadErrorReports(), isEmpty);
  });

  test(
    'an undeliverable report is retried in order, a refused one is dropped',
    () async {
      final cache = OperatorControlCache(db);
      final target = service();
      await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');

      // The server is away: both reports wait in order, nothing is sent.
      client.errorOutage = Exception('sync service returned 503');
      await target.reportError(Exception('first failure'), StackTrace.current);
      await target.reportError(Exception('second failure'), StackTrace.current);
      expect(await cache.loadErrorReports(), hasLength(2));
      expect(client.sentErrors, isEmpty);

      // Each session retries from the head of the queue. The first report
      // uses up its three attempts, then the second one starts on its own.
      Future<List<String>> session() async {
        await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
        return [
          for (final r in await cache.loadErrorReports())
            r.message.replaceFirst('Exception: ', ''),
        ];
      }

      expect(await session(), ['second failure']);
      expect(await session(), ['second failure']);
      expect(await session(), isEmpty);
      expect(client.sentErrors, isEmpty);

      // The server refuses what it receives: the report is let go, not retried.
      client.errorOutage = null;
      client.rejectErrors = true;
      await target.reportError(Exception('refused'), StackTrace.current);
      expect(await cache.loadErrorReports(), isEmpty);
      expect(client.sentErrors, isEmpty);
    },
  );

  test('a flood of distinct failures is capped', () async {
    final target = service();
    for (var i = 0; i < 12; i++) {
      await target.reportError(Exception('failure $i'), StackTrace.current);
    }
    expect(client.sentErrors, hasLength(5));
  });

  test('only canonical, scrubbed telemetry leaves the device', () async {
    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');

    target.track('customer_name_viewed', {'customer_name': 'Ahmed'});
    target.track(TelemetryEventNames.saleCompleted, {
      'phone': '01012345678',
      'lines': 2,
      'note': 'ok',
    });
    await settle(target);

    expect(client.sentEvents, hasLength(1));
    final event = client.sentEvents.single;
    expect(event.eventName, TelemetryEventNames.saleCompleted);
    expect(event.eventId, matches(RegExp(r'^[0-9a-f-]{36}$')));
    // The phone key is a forbidden one and is dropped; operational values stay.
    expect(event.metadata.keys, unorderedEquals(['lines', 'note']));
    expect(event.metadata['lines'], 2);
    expect(event.metadata['note'], 'ok');
    final body = event.toSanitizedJson();
    expect(body.toString(), isNot(contains('01012345678')));
    expect(body.toString(), isNot(contains('customer_name')));
    expect(await OperatorControlCache(db).loadTelemetryEvents(), isEmpty);
  });

  test('telemetry queued offline is sent by the next session', () async {
    client.telemetry = false;
    final target = service();
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    target.track(TelemetryEventNames.shiftClosed);
    target.track(TelemetryEventNames.backupExported);
    await settle(target);
    final queued = await OperatorControlCache(db).loadTelemetryEvents();
    expect(queued.map((e) => e.eventName), [
      TelemetryEventNames.shiftClosed,
      TelemetryEventNames.backupExported,
    ]);

    client.telemetry = true;
    await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(
      client.sentEvents.map((e) => e.eventName),
      queued.map((e) => e.eventName),
    );
    // Idempotency comes from the event id the server already stored.
    expect(
      client.sentEvents.map((e) => e.eventId),
      queued.map((e) => e.eventId),
    );
    expect(await OperatorControlCache(db).loadTelemetryEvents(), isEmpty);
  });

  test('a queue holding a non-canonical event never sends it', () async {
    final cache = OperatorControlCache(db);
    await cache.saveTelemetryEvents([
      TelemetryEvent(
        eventId: '11111111-1111-4111-8111-111111111111',
        eventName: 'customer_name_viewed',
      ),
      TelemetryEvent(
        eventId: '11111111-1111-4111-8111-111111111112',
        eventName: TelemetryEventNames.saleCompleted,
      ),
      TelemetryEvent(
        eventId: 'not-a-uuid',
        eventName: TelemetryEventNames.saleCompleted,
      ),
    ]);
    await service().refresh(merchantId: 'merchant-1', branchId: 'branch-1');
    expect(client.sentEvents.map((e) => e.eventId), [
      '11111111-1111-4111-8111-111111111112',
    ]);
    expect(await cache.loadTelemetryEvents(), isEmpty);
  });

  test(
    'flags silence the channels without discarding what is queued',
    () async {
      client.serverFlags = {
        FeatureFlagKeys.telemetry: false,
        FeatureFlagKeys.errorReporting: false,
      };
      final target = service();
      await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
      expect(await target.isEnabled(FeatureFlagKeys.telemetry), isFalse);

      // Telemetry that is off is not even collected.
      target.track(TelemetryEventNames.saleCompleted);
      await settle(target);
      expect(await OperatorControlCache(db).loadTelemetryEvents(), isEmpty);
      expect(client.sentEvents, isEmpty);

      await target.reportError(Exception('while silenced'), StackTrace.current);
      expect(client.sentErrors, isEmpty);
      expect(await OperatorControlCache(db).loadErrorReports(), hasLength(1));

      // Turning the channels back on releases the waiting report.
      client.serverFlags = {FeatureFlagKeys.errorReporting: true};
      await target.refresh(merchantId: 'merchant-1', branchId: 'branch-1');
      expect(client.sentErrors.map((r) => r.message), [
        'Exception: while silenced',
      ]);
    },
  );

  test('posted actions map to milestones and nothing else', () async {
    expect(
      OperatorControlServiceImpl.telemetryNameForPosting('sale.checkout'),
      TelemetryEventNames.saleCompleted,
    );
    expect(
      OperatorControlServiceImpl.telemetryNameForPosting('purchase.receive'),
      TelemetryEventNames.purchaseReceived,
    );
    expect(
      OperatorControlServiceImpl.telemetryNameForPosting('sale.return'),
      TelemetryEventNames.returnProcessed,
    );
    expect(
      OperatorControlServiceImpl.telemetryNameForPosting('purchase.return'),
      TelemetryEventNames.returnProcessed,
    );
    expect(
      OperatorControlServiceImpl.telemetryNameForPosting('shift.close'),
      TelemetryEventNames.shiftClosed,
    );
    for (final action in [
      'sale.void',
      'sale.exchange',
      'expense.record',
      'money.transfer',
      'shift.open',
      'approval.emergency_override',
    ]) {
      expect(
        OperatorControlServiceImpl.telemetryNameForPosting(action),
        isNull,
      );
    }

    final target = service();
    target.trackPosting('sale.void');
    target.trackPosting('money.transfer');
    target.trackPosting('sale.checkout');
    await settle(target);
    expect(client.sentEvents.map((e) => e.eventName), [
      TelemetryEventNames.saleCompleted,
    ]);
  });

  test(
    'a sync session that reaches the server refreshes the control plane',
    () async {
      final merchantId = 'merchant-1';
      final branchId = 'branch-1';
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: merchantId,
              merchantCode: 'M001',
              businessName: 'متجر الاختبار',
              businessPreset: 'general_trade',
              createdAt: Value(now),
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
              createdAt: Value(now),
            ),
          );
      client.serverMessages = [_message('live', now: now)];
      client.serverFlags = {'new_pos': true};
      final target = service();
      final connectivity = ConnectivityService(autoStart: false);
      connectivity.setMockStatus(true);
      final repository = SyncRepositoryImpl(
        db,
        client,
        connectivity,
        operatorControl: target,
      );

      final result = await repository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(result.isSuccess, isTrue);
      expect((await target.activeMessages()).map((m) => m.id), ['live']);
      expect(await target.isEnabled('new_pos'), isTrue);

      // An offline session neither reads nor disturbs the cached values.
      connectivity.setMockStatus(false);
      final offline = await repository.syncAll(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(offline.isConnected, isFalse);
      expect(client.flagReads, 1);
      expect(await target.isEnabled('new_pos'), isTrue);
      connectivity.dispose();
    },
  );
}
