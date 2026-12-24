import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';

void main() {
  group('Sync Domain Models Unit Tests', () {
    test('SyncEvent correctly serializes to and from JSON', () {
      final now = DateTime(2026, 9, 13, 10, 0);
      final event = SyncEvent(
        id: 'evt-101',
        merchantId: 'm-1',
        branchId: 'b-1',
        entityType: 'sale',
        entityId: 'sale-001',
        operation: 'insert',
        payload: const {'id': 'sale-001', 'total': 25000},
        version: 1,
        status: SyncEventStatus.pending,
        retryCount: 0,
        createdAt: now,
      );

      final json = event.toJson();
      expect(json['id'], equals('evt-101'));
      expect(json['entity_type'], equals('sale'));
      expect(json['status'], equals('pending'));

      final parsed = SyncEvent.fromJson(json);
      expect(parsed, equals(event));
    });

    test('SyncEvent fromEntry correctly parses SyncOutboxEntry', () {
      final now = DateTime(2026, 9, 13, 10, 0);
      final entry = SyncOutboxEntry(
        id: 'evt-102',
        merchantId: 'm-1',
        branchId: 'b-1',
        entityType: 'customer',
        entityId: 'cust-001',
        operation: 'update',
        payload: '{"name":"أحمد علي","phone":"01011111111"}',
        version: 2,
        status: 'syncing',
        retryCount: 1,
        lastError: null,
        createdAt: now,
        syncedAt: null,
        windowUncertain: false,
      );

      final event = SyncEvent.fromEntry(entry);
      expect(event.id, equals('evt-102'));
      expect(event.status, equals(SyncEventStatus.syncing));
      expect(event.payload['name'], equals('أحمد علي'));
      expect(event.version, equals(2));
    });

    test('SyncPushResult and SyncSessionResult evaluate success metrics correctly', () {
      const pushSuccess = SyncPushResult(
        successfulEventIds: ['e1', 'e2'],
        failedEventErrors: {},
      );
      expect(pushSuccess.isFullSuccess, isTrue);

      const pushPartial = SyncPushResult(
        successfulEventIds: ['e1'],
        failedEventErrors: {'e2': 'Network error'},
      );
      expect(pushPartial.isFullSuccess, isFalse);

      final sessionSuccess = SyncSessionResult(
        pushedCount: 5,
        failedPushCount: 0,
        pulledCount: 2,
        isConnected: true,
        timestamp: DateTime.now(),
      );
      expect(sessionSuccess.isSuccess, isTrue);

      final sessionFailed = SyncSessionResult(
        pushedCount: 2,
        failedPushCount: 1,
        pulledCount: 0,
        isConnected: true,
        errorMessage: 'Some events failed',
        timestamp: DateTime.now(),
      );
      expect(sessionFailed.isSuccess, isFalse);
    });

    test('SyncRemoteUpdate parses remote delta update', () {
      final now = DateTime(2026, 9, 13, 10, 30);
      final update = SyncRemoteUpdate(
        id: 'upd-001',
        entityType: 'approval_request',
        entityId: 'app-999',
        action: 'approval',
        data: const {'status': 'approved', 'approved_by': 'owner-1'},
        timestamp: now,
      );

      final json = update.toJson();
      expect(json['action'], equals('approval'));

      final parsed = SyncRemoteUpdate.fromJson(json);
      expect(parsed, equals(update));
    });
  });
}
