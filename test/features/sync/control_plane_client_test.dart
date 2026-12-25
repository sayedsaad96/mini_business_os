import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/sync/data/services/operator_control_cache.dart';
import 'package:mini_business_os/features/sync/data/services/server_cloud_sync_client.dart';
import 'package:mini_business_os/features/sync/domain/models/operator_control_models.dart';

void main() {
  test('PiiSanitizer strips phone numbers, emails, PINs, bearer tokens, and forbidden keys', () {
    final scrubbed = PiiSanitizer.scrubText(
      'Failed for user@example.com phone 01012345678 pin=7416 Authorization Bearer abc.def.ghi',
    );
    expect(scrubbed, isNot(contains('user@example.com')));
    expect(scrubbed, isNot(contains('01012345678')));
    expect(scrubbed, isNot(contains('7416')));
    expect(scrubbed, isNot(contains('abc.def.ghi')));
    expect(scrubbed, contains('[EMAIL_REDACTED]'));
    expect(scrubbed, contains('[PHONE_REDACTED]'));
    expect(scrubbed, contains('Bearer [REDACTED]'));

    final meta = PiiSanitizer.scrubMetadata({
      'customer_name': 'Ahmed',
      'phone': '01012345678',
      'pin_hash': 'hash',
      'device_token': 'secret',
      'invoice_items': 'private',
      'branch_count': 2,
      'note': 'ok for admin@mbos.test',
    });
    expect(meta.containsKey('customer_name'), isFalse);
    expect(meta.containsKey('phone'), isFalse);
    expect(meta.containsKey('pin_hash'), isFalse);
    expect(meta.containsKey('device_token'), isFalse);
    expect(meta.containsKey('invoice_items'), isFalse);
    expect(meta['branch_count'], 2);
    expect(meta['note'], 'ok for [EMAIL_REDACTED]');
  });

  test('ServerCloudSyncClient fetches messages/flags and sends sanitized errors and deduplicated telemetry', () async {
    final captured = <({String method, String path, Map<String, dynamic>? body})>[];
    final client = ServerCloudSyncClient(
      baseUrl: 'https://example.supabase.co/functions/v1/gateway',
      authHeaders: () => {'Authorization': 'Bearer device-jwt'},
      transport: (uri, {method = 'GET', headers = const {}, body}) async {
        captured.add((method: method, path: uri.path, body: body));
        if (uri.path.endsWith('/sync/health')) {
          return {
            'ok': true,
            'capabilities': [
              'operator_messages_v1',
              'error_reporting_v1',
              'feature_flags_v1',
              'telemetry_v1',
            ],
          };
        }
        if (uri.path.endsWith('/sync/messages')) {
          return {
            'ok': true,
            'data': [
              {
                'id': 'msg-1',
                'title': 'تحديث مجدول',
                'body': 'سيتم التحديث الساعة 2 صباحاً',
                'severity': 'info',
                'target_scope': 'branch',
                'expires_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 2))
                    .toIso8601String(),
              },
            ],
          };
        }
        if (uri.path.endsWith('/sync/feature-flags')) {
          return {
            'ok': true,
            'data': {'new_pos': true, 'promo_banner': false},
          };
        }
        if (uri.path.endsWith('/sync/errors')) {
          return {'ok': true, 'data': {'id': 'err-1', 'occurrence_count': 1}};
        }
        if (uri.path.endsWith('/sync/telemetry')) {
          return {'ok': true, 'data': {'duplicate': false}};
        }
        throw StateError('Unexpected URI: $uri');
      },
    );

    expect(await client.checkConnection(), isTrue);
    expect(client.supportsOperatorMessages, isTrue);
    expect(client.supportsErrorReporting, isTrue);
    expect(client.supportsFeatureFlags, isTrue);
    expect(client.supportsTelemetry, isTrue);

    final messages = await client.fetchOperatorMessages();
    expect(messages, hasLength(1));
    expect(messages.single.title, 'تحديث مجدول');

    final flags = await client.fetchFeatureFlags();
    expect(flags.isEnabled('new_pos'), isTrue);
    expect(flags.isEnabled('promo_banner'), isFalse);

    expect(
      await client.submitSanitizedError(
        const SanitizedErrorReport(
          fingerprintHash: 'fp-err-1',
          appVersion: '1.0.0',
          platform: 'windows',
          severity: 'high',
          message: 'DB error for customer@test.com phone 01099887766',
        ),
      ),
      isTrue,
    );
    final errReq = captured.lastWhere((c) => c.path.endsWith('/sync/errors'));
    expect(errReq.body?['message_sanitized'], isNot(contains('01099887766')));
    expect(errReq.body?['message_sanitized'], isNot(contains('customer@test.com')));

    const event = TelemetryEvent(
      eventId: '11111111-1111-1111-1111-111111111111',
      eventName: TelemetryEventNames.saleCompleted,
      metadata: {'phone': '01012345678', 'has_tax': true},
    );
    expect(await client.submitTelemetryEvent(event), isTrue);
    expect(await client.submitTelemetryEvent(event), isTrue);
    final telReqs =
        captured.where((c) => c.path.endsWith('/sync/telemetry')).toList();
    expect(telReqs, hasLength(2));
    expect(telReqs[0].body?['event_id'], event.eventId);
    expect(telReqs[1].body?['event_id'], event.eventId);
    expect((telReqs[0].body?['metadata'] as Map).containsKey('phone'), isFalse);
  });

  test('OperatorControlCache persists feature flags and filters expired messages offline', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final cache = OperatorControlCache(db);
      final now = DateTime.utc(2026, 12, 25, 12);

      await cache.saveFeatureFlags(
        'branch-1',
        FeatureFlagSet(const {'new_pos': true}, fetchedAt: now),
      );
      await cache.saveMessages('branch-1', [
        OperatorMessage(
          id: 'active-msg',
          title: 'Active',
          body: 'Still valid',
          expiresAt: now.add(const Duration(hours: 1)),
          targetScope: 'merchant',
        ),
        OperatorMessage(
          id: 'expired-msg',
          title: 'Expired',
          body: 'Too old',
          expiresAt: now.subtract(const Duration(minutes: 1)),
          targetScope: 'all',
        ),
      ]);

      final loadedFlags = await cache.loadFeatureFlags('branch-1');
      expect(loadedFlags.isEnabled('new_pos'), isTrue);
      expect(loadedFlags.isEnabled('unknown', defaultValue: false), isFalse);

      final loadedMsgs = await cache.loadActiveMessages('branch-1', now: now);
      expect(loadedMsgs.map((m) => m.id), ['active-msg']);
    } finally {
      await db.close();
    }
  });
}
