import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/data/services/http_activation_client.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/services/activation_client.dart';

import '../../support/staff_pin_fixture.dart';

Map<String, dynamic> _registrationPayload({
  String merchantId = 'mer-server-1',
  String branchId = 'branch-server-1',
  String deviceId = 'device-server-1',
  String writerId = 'writer-server-1',
}) =>
    {
      'registration': {
        'merchant_id': merchantId,
        'branch_id': branchId,
        'device_id': deviceId,
        'writer_id': writerId,
        'merchant_code': 'MER-90001',
        'business_name': 'نشاط الإنتاج',
        'branch_code': 'MER-90001-B01',
        'branch_name': 'الفرع الرئيسي',
        'business_preset': 'general_trade',
        'entitlement_expires_at': '2027-01-01T00:00:00.000',
        'entitlement_signature': 'sig-from-server-key',
      },
    };

void main() {
  group('ActivationRegistration', () {
    test('parses the server payload and keeps server identities verbatim', () {
      final registration = ActivationRegistration.fromJson(
        _registrationPayload(),
      );
      expect(registration.merchantId, 'mer-server-1');
      expect(registration.branchId, 'branch-server-1');
      expect(registration.deviceId, 'device-server-1');
      expect(registration.writerId, 'writer-server-1');
      expect(registration.branchCode, 'MER-90001-B01');
      expect(registration.entitlementExpiresAt, DateTime(2027));
      expect(registration.entitlementSignature, 'sig-from-server-key');
    });

    test('rejects payloads missing required identity fields', () {
      final payload = _registrationPayload()..['registration']['device_id'] = '';
      expect(
        () => ActivationRegistration.fromJson(payload),
        throwsFormatException,
      );
    });

    test('rejects payloads without an entitlement expiry', () {
      final payload = _registrationPayload()
        ..['registration'].remove('entitlement_expires_at');
      expect(
        () => ActivationRegistration.fromJson(payload),
        throwsFormatException,
      );
    });
  });

  group('HttpActivationClient contract', () {
    test('sends the redemption request and returns the registration', () async {
      ActivationRequest? received;
      final client = HttpActivationClient(
        baseUrl: 'https://sync.example.com/v1',
        transport: (uri, headers, body) async {
          expect(uri.host, 'sync.example.com');
          expect(uri.path, '/v1/activation/redeem');
          received = ActivationRequest(
            code: body['code'] as String,
            deviceName: body['device_name'] as String,
            deviceFingerprint: body['device_fingerprint'] as String,
            platform: body['platform'] as String,
          );
          return _registrationPayload();
        },
      );

      final registration = await client.redeem(
        ActivationRequest(
          code: 'REAL-CODE-1',
          deviceName: 'كاشير 1',
          deviceFingerprint: 'fp-1',
          platform: 'windows',
        ),
      );
      expect(received?.code, 'REAL-CODE-1');
      expect(received?.deviceFingerprint, 'fp-1');
      expect(registration.merchantId, 'mer-server-1');
    });

    test('a consumed or expired code surfaces as a server rejection', () async {
      final client = HttpActivationClient(
        baseUrl: 'https://sync.example.com',
        transport: (_, _, _) async =>
            throw const FormatException('activation code expired'),
      );
      await expectLater(
        client.redeem(
          ActivationRequest(
            code: 'USED-CODE',
            deviceName: 'كاشير 1',
            deviceFingerprint: 'fp-1',
            platform: 'windows',
          ),
        ),
        throwsFormatException,
      );
    });

    test('a retry of the same device returns the original registration', () async {
      // The server keeps registration idempotent per device fingerprint; the
      // client passes the original registration through on retries.
      final client = HttpActivationClient(
        baseUrl: 'https://sync.example.com',
        transport: (_, _, _) async => _registrationPayload(),
      );
      final request = ActivationRequest(
        code: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        deviceFingerprint: 'fp-1',
        platform: 'windows',
      );
      final first = await client.redeem(request);
      final retry = await client.redeem(request);
      expect(retry, first);
    });
  });

  group('ActivationRepositoryImpl production redemption', () {
    late AppDatabase db;
    late AppDatabase secondDeviceDb;
    var serverCalls = 0;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      secondDeviceDb = AppDatabase.forTesting(NativeDatabase.memory());
      serverCalls = 0;
    });

    tearDown(() async {
      await db.close();
      await secondDeviceDb.close();
    });

    ActivationClient clientThatRecords() => HttpActivationClient(
          baseUrl: 'https://sync.example.com',
          transport: (_, _, _) async {
            serverCalls++;
            return _registrationPayload();
          },
        );

    test('server redemption persists server-issued identities atomically', () async {
      final repository = ActivationRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
        client: clientThatRecords(),
        deviceFingerprint: () async => 'fp-stable',
      );

      await repository.activateDevice(
        activationCode: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        ownerPin: '1234',
      );

      expect(serverCalls, 1);
      final merchant = await db.select(db.merchants).getSingle();
      final branch = await db.select(db.branches).getSingle();
      final device = await db.select(db.devices).getSingle();
      expect(merchant.id, 'mer-server-1');
      expect(merchant.businessName, 'نشاط الإنتاج');
      expect(branch.id, 'branch-server-1');
      expect(branch.merchantId, 'mer-server-1');
      expect(device.id, 'device-server-1');
      expect(device.merchantId, 'mer-server-1');
      expect(device.branchId, 'branch-server-1');
      expect(await repository.isDeviceActivated(), isTrue);

      // The local owner file stays separate from the cloud identity, and the
      // raw code is never written to the audit trail.
      final audit = await db.select(db.auditLogs).getSingle();
      expect(audit.detailsJson, contains('"mode":"production"'));
      expect(audit.detailsJson, isNot(contains('REAL-CODE-1')));
    });

    test('a second device with the same code activates its own database rows',
        () async {
      final first = ActivationRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
        client: clientThatRecords(),
        deviceFingerprint: () async => 'fp-a',
      );
      await first.activateDevice(
        activationCode: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        ownerPin: '1234',
      );
      final second = ActivationRepositoryImpl(
        secondDeviceDb,
        credentials: testStaffPinCredentials(secondDeviceDb),
        client: clientThatRecords(),
        deviceFingerprint: () async => 'fp-b',
      );
      await second.activateDevice(
        activationCode: 'REAL-CODE-1',
        deviceName: 'كاشير 2',
        ownerPin: '5678',
      );
      expect(serverCalls, 2);
      expect(
        (await secondDeviceDb.select(secondDeviceDb.devices).getSingle()).id,
        'device-server-1',
      );
    });

    test('an already activated device refuses redemption without a server call',
        () async {
      final repository = ActivationRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
        client: clientThatRecords(),
        deviceFingerprint: () async => 'fp-stable',
      );
      await repository.activateDevice(
        activationCode: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        ownerPin: '1234',
      );
      expect(serverCalls, 1);

      await expectLater(
        repository.activateDevice(
          activationCode: 'REAL-CODE-2',
          deviceName: 'كاشير 1',
          ownerPin: '1234',
        ),
        throwsStateError,
      );
      expect(serverCalls, 1);
      expect(await db.select(db.devices).get(), hasLength(1));
    });

    test('a failed redemption leaves no partial rows behind', () async {
      final repository = ActivationRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
        client: HttpActivationClient(
          baseUrl: 'https://sync.example.com',
          transport: (_, _, _) async =>
              throw const FormatException('activation code expired'),
        ),
        deviceFingerprint: () async => 'fp-stable',
      );

      await expectLater(
        repository.activateDevice(
          activationCode: 'REAL-CODE-1',
          deviceName: 'كاشير 1',
          ownerPin: '1234',
        ),
        throwsFormatException,
      );
      expect(await db.select(db.merchants).get(), isEmpty);
      expect(await db.select(db.branches).get(), isEmpty);
      expect(await db.select(db.devices).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
    });
  });
}
