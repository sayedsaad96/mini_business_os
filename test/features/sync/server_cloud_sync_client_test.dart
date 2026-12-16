import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/sync/data/services/server_cloud_sync_client.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';

SyncEvent _event(String id) => SyncEvent(
      id: id,
      merchantId: 'mer-1',
      branchId: 'branch-1',
      entityType: 'product',
      entityId: 'p-$id',
      operation: 'insert',
      payload: const {'name': 'صنف'},
      createdAt: DateTime(2026, 1, 1),
    );

SyncRemoteUpdate _update(String id) => SyncRemoteUpdate(
      id: id,
      entityType: 'product',
      entityId: 'p-$id',
      action: 'upsert',
      data: const {'name': 'صنف محدث'},
      timestamp: DateTime(2026, 1, 2),
    );

void main() {
  group('ServerCloudSyncClient', () {
    test('checkConnection reaches the health endpoint', () async {
      Uri? called;
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com/v1',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          called = uri;
          return {'ok': true};
        },
      );
      expect(await client.checkConnection(), isTrue);
      expect(called?.path, '/v1/sync/health');
    });

    test('pushEvents returns one outcome per submitted event', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          bodies.add(body!);
          return {
            'results': [
              {'id': 'e1', 'ok': true},
              {'id': 'e2', 'ok': false, 'error': 'مرفوض'},
            ],
          };
        },
      );
      final result = await client.pushEvents([_event('e1'), _event('e2')]);
      expect(result.successfulEventIds, ['e1']);
      expect(result.failedEventErrors['e2'], 'مرفوض');
      expect(bodies.single['events'], hasLength(2));
    });

    test('a missing or partial acknowledgement is an ambiguous failure',
        () async {
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          return {
            'results': [
              {'id': 'e1', 'ok': true},
            ],
          };
        },
      );
      await expectLater(
        client.pushEvents([_event('e1'), _event('e2')]),
        throwsFormatException,
      );
    });

    test('posting bundles require authenticated transport and matching hash', () async {
      final event = SyncEvent(
        id: 'posting-event', merchantId: 'mer-1', branchId: 'branch-1',
        entityType: 'posting_bundle', entityId: 'transaction-1', operation: 'insert',
        payload: const {'payload_hash': 'original'}, createdAt: DateTime(2026, 1, 1),
      );
      var responseHash = 'different';
      Future<Map<String, dynamic>> transport(Uri uri, {
        String method = 'GET', Map<String, String> headers = const {}, Map<String, dynamic>? body,
      }) async => uri.path.endsWith('/health')
        ? {'ok': true, 'capabilities': ['posting_bundles_v2']}
        : {'results': [{'id': event.id, 'ok': true, 'payload_hash': responseHash}]};
      final anonymous = ServerCloudSyncClient(baseUrl: 'https://sync.example.com', transport: transport);
      await anonymous.checkConnection();
      expect(anonymous.supportsPostingBundles, isFalse);
      final signedIn = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com', transport: transport,
        authHeaders: () => {'Authorization': 'Bearer test-device'},
      );
      await signedIn.checkConnection();
      expect(signedIn.supportsPostingBundles, isTrue);
      await expectLater(signedIn.pushEvents([event]), throwsFormatException);
      responseHash = 'original';
      expect((await signedIn.pushEvents([event])).successfulEventIds, [event.id]);
    });

    test('pushEvents splits large batches and acknowledges each', () async {
      final events = List.generate(120, (i) => _event('e$i'));
      final sizes = <int>[];
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          final events = (body!['events'] as List).cast<Map<String, dynamic>>();
          sizes.add(events.length);
          return {
            'results': events
                .map((e) => {'id': e['id'], 'ok': true})
                .toList(),
          };
        },
      );
      final result = await client.pushEvents(events);
      expect(sizes, [50, 50, 20]);
      expect(result.successfulEventIds, hasLength(120));
    });

    test('pullDelta resumes from the after cursor and follows pages', () async {
      final calls = <Uri>[];
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          calls.add(uri);
          final after = uri.queryParameters['after'];
          if (after == null || after == 'cursor-0') {
            return {
              'updates': [_update('u1').toJson()],
              'next_cursor': 'cursor-1',
            };
          }
          return {
            'updates': [_update('u2').toJson()],
            'next_cursor': null,
          };
        },
      );

      final delta = await client.pullDelta(
        merchantId: 'mer-1',
        branchId: 'branch-1',
        after: 'cursor-0',
      );
      expect(calls.first.queryParameters['after'], 'cursor-0');
      expect(calls.first.queryParameters['scope'], 'control');
      expect(calls.last.queryParameters['after'], 'cursor-1');
      expect(delta.updates.map((u) => u.id), ['u1', 'u2']);
      expect(delta.nextCursor, isNull);
    });

    test('posting pulls request the posting scope explicitly', () async {
      Uri? called;
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          called = uri;
          return {'scope': 'posting', 'updates': [], 'next_cursor': 'p-1'};
        },
      );
      final delta = await client.pullDelta(
        merchantId: 'mer-1',
        branchId: 'branch-1',
        scope: SyncScope.posting,
      );
      expect(called?.queryParameters['scope'], 'posting');
      expect(delta.nextCursor, 'p-1');
    });

    test('a delta from the wrong scope is rejected', () async {
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          return {'scope': 'posting', 'updates': [], 'next_cursor': null};
        },
      );
      await expectLater(
        client.pullDelta(merchantId: 'mer-1', scope: SyncScope.control),
        throwsFormatException,
      );
    });

    test('server rejection codes are preserved for permanent failure', () async {
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          return {
            'results': [
              {
                'id': 'e1',
                'ok': false,
                'error_code': 'payload_hash_mismatch',
                'error': 'fingerprint does not match',
              },
            ],
          };
        },
      );
      final result = await client.pushEvents([_event('e1')]);
      expect(
        result.failedEventErrors['e1'],
        'payload_hash_mismatch: fingerprint does not match',
      );
    });

    test('a posting pull follows more than 200 events across pages', () async {
      var calls = 0;
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          calls++;
          final after = uri.queryParameters['after'];
          if (after == null) {
            return {
              'scope': 'posting',
              'updates': [
                for (var index = 0; index < 200; index++)
                  _update('u$index').toJson(),
              ],
              'next_cursor': 'page-1',
            };
          }
          if (after == 'page-1') {
            return {
              'scope': 'posting',
              'updates': [_update('u200').toJson()],
              'next_cursor': 'page-2',
            };
          }
          return {
            'scope': 'posting',
            'updates': const [],
            'next_cursor': 'page-2',
          };
        },
      );

      final delta = await client.pullDelta(
        merchantId: 'mer-1',
        branchId: 'branch-1',
        scope: SyncScope.posting,
      );

      expect(calls, 3);
      expect(delta.updates, hasLength(201));
      expect(delta.updates.last.id, 'u200');
      expect(delta.nextCursor, 'page-2');
    });

    test('a delta response without updates is rejected', () async {
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          return {'next_cursor': null};
        },
      );
      await expectLater(
        client.pullDelta(merchantId: 'mer-1'),
        throwsFormatException,
      );
    });

    test('a server stuck on the same cursor does not loop forever', () async {
      var calls = 0;
      final client = ServerCloudSyncClient(
        baseUrl: 'https://sync.example.com',
        transport: (uri, {method = 'GET', headers = const {}, body}) async {
          calls++;
          return {
            'updates': [_update('u1').toJson()],
            'next_cursor': 'cursor-1',
          };
        },
      );
      final delta = await client.pullDelta(
        merchantId: 'mer-1',
        after: 'cursor-1',
      );
      expect(calls, 1);
      expect(delta.updates, hasLength(1));
    });
  });
}
