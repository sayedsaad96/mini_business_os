import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:uuid/uuid.dart';

void main() {
  late AppDatabase db;
  const uuid = Uuid();

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('SyncOutbox Table Database Integration Tests', () {
    test('schemaVersion is 16', () {
      expect(db.schemaVersion, equals(16));
    });

    test('can insert, query pending, and update sync outbox events', () async {
      final merchantId = uuid.v4();
      final event1Id = uuid.v4();
      final event2Id = uuid.v4();

      final now = DateTime.now();

      // Insert two events
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: event1Id,
              merchantId: merchantId,
              entityType: 'sale',
              entityId: 'sale-001',
              operation: 'insert',
              payload: '{"id":"sale-001","total":15000}',
              createdAt: now.subtract(const Duration(minutes: 5)),
            ),
          );

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: event2Id,
              merchantId: merchantId,
              entityType: 'customer',
              entityId: 'cust-001',
              operation: 'update',
              payload: '{"id":"cust-001","name":"محمد أحمد"}',
              createdAt: now,
            ),
          );

      // Query pending ordered by createdAt ASC
      final pendingQuery = db.select(db.syncOutbox)
        ..where((tbl) => tbl.status.equals('pending'))
        ..orderBy([(tbl) => OrderingTerm.asc(tbl.createdAt)]);

      final pendingEvents = await pendingQuery.get();

      expect(pendingEvents.length, equals(2));
      expect(pendingEvents.first.id, equals(event1Id));
      expect(pendingEvents.first.entityType, equals('sale'));
      expect(pendingEvents.first.status, equals('pending'));
      expect(pendingEvents.first.retryCount, equals(0));
      expect(pendingEvents.last.id, equals(event2Id));

      // Transition event 1 to synced
      await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(event1Id))).write(
        SyncOutboxCompanion(
          status: const Value('synced'),
          syncedAt: Value(DateTime.now()),
        ),
      );

      final remainingPending = await pendingQuery.get();
      expect(remainingPending.length, equals(1));
      expect(remainingPending.first.id, equals(event2Id));

      final syncedEvent = await (db.select(db.syncOutbox)
            ..where((tbl) => tbl.id.equals(event1Id)))
          .getSingle();
      expect(syncedEvent.status, equals('synced'));
      expect(syncedEvent.syncedAt, isNotNull);
    });

    test('can record failed sync attempt with retryCount and lastError', () async {
      final merchantId = uuid.v4();
      final eventId = uuid.v4();

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: eventId,
              merchantId: merchantId,
              entityType: 'expense',
              entityId: 'exp-001',
              operation: 'insert',
              payload: '{"id":"exp-001"}',
              createdAt: DateTime.now(),
            ),
          );

      // Simulate failure
      await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(eventId))).write(
        const SyncOutboxCompanion(
          status: Value('failed'),
          retryCount: Value(1),
          lastError: Value('Connection timed out to Supabase host'),
        ),
      );

      final failed = await (db.select(db.syncOutbox)..where((tbl) => tbl.id.equals(eventId))).getSingle();
      expect(failed.status, equals('failed'));
      expect(failed.retryCount, equals(1));
      expect(failed.lastError, contains('Connection timed out'));
    });
  });
}
