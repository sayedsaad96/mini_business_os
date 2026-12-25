import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/data/services/http_activation_client.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/models/device_role.dart';
import 'package:mini_business_os/features/activation/domain/services/activation_client.dart';

import '../../support/staff_pin_fixture.dart';

Map<String, dynamic> _registrationPayload({
  String merchantId = 'mer-server-1',
  String branchId = 'branch-server-1',
  String deviceId = 'device-server-1',
  String role = 'writer',
  String? writerId = 'writer-server-1',
  int writerEpoch = 1,
}) => {
  'registration': {
    'merchant_id': merchantId,
    'branch_id': branchId,
    'device_id': deviceId,
    'role': role,
    'writer_id': writerId,
    'writer_epoch': role == 'owner' ? 0 : writerEpoch,
    'merchant_code': 'MER-90001',
    'business_name': 'نشاط الإنتاج',
    'branch_code': 'MER-90001-B01',
    'branch_name': 'الفرع الرئيسي',
    'business_preset': 'general_trade',
    'entitlement_expires_at': '2027-01-01T00:00:00.000',
    'entitlement_signature': 'sig-from-server-key',
  },
};

class _RecordingActivationClient implements ActivationClient {
  _RecordingActivationClient(this.respond);

  final ActivationRegistration Function(ActivationRequest request) respond;
  final requests = <ActivationRequest>[];

  @override
  Future<ActivationRegistration> redeem(ActivationRequest request) async {
    requests.add(request);
    return respond(request);
  }
}

void main() {
  group('ActivationRegistration', () {
    test('parses the server payload and keeps server identities verbatim', () {
      final registration = ActivationRegistration.fromJson(
        _registrationPayload(),
      );
      expect(registration.merchantId, 'mer-server-1');
      expect(registration.branchId, 'branch-server-1');
      expect(registration.deviceId, 'device-server-1');
      expect(registration.role, DeviceRole.writer);
      expect(registration.writerId, 'writer-server-1');
      expect(registration.writerEpoch, 1);
      expect(registration.branchCode, 'MER-90001-B01');
      expect(registration.entitlementExpiresAt, DateTime(2027));
      expect(registration.entitlementSignature, 'sig-from-server-key');
    });

    test('parses an owner pairing registration without a writer binding', () {
      final registration = ActivationRegistration.fromJson(
        _registrationPayload(role: 'owner', writerId: null),
      );
      expect(registration.role, DeviceRole.owner);
      expect(registration.writerId, isNull);
      expect(registration.writerEpoch, 0);
    });

    test(
      'rejects writer registrations without an epoch or writer identity',
      () {
        final missingEpoch = _registrationPayload()
          ..['registration'].remove('writer_epoch');
        expect(
          () => ActivationRegistration.fromJson(missingEpoch),
          throwsFormatException,
        );
        final zeroEpoch = _registrationPayload()
          ..['registration']['writer_epoch'] = 0;
        expect(
          () => ActivationRegistration.fromJson(zeroEpoch),
          throwsFormatException,
        );
        final ownerWithWriter = _registrationPayload()
          ..['registration']['role'] = 'owner';
        expect(
          () => ActivationRegistration.fromJson(ownerWithWriter),
          throwsFormatException,
        );
        final ownerWithEpoch = _registrationPayload(
          role: 'owner',
          writerId: null,
        )..['registration']['writer_epoch'] = 2;
        expect(
          () => ActivationRegistration.fromJson(ownerWithEpoch),
          throwsFormatException,
        );
      },
    );

    test('rejects payloads missing required identity fields', () {
      final payload = _registrationPayload()
        ..['registration']['device_id'] = '';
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
      Map<String, dynamic>? sentBody;
      final client = HttpActivationClient(
        baseUrl: 'https://sync.example.com/v1',
        transport: (uri, headers, body) async {
          expect(uri.host, 'sync.example.com');
          expect(uri.path, '/v1/activation/redeem');
          sentBody = body;
          return _registrationPayload();
        },
      );

      final request = ActivationRequest(
        code: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        deviceFingerprint: 'fp-1',
        platform: 'windows',
      );
      final registration = await client.redeem(request);
      expect(sentBody?['code'], 'REAL-CODE-1');
      expect(sentBody?['kind'], 'operational');
      expect(
        sentBody?['idempotency_key'],
        ActivationRequest.deriveIdempotencyKey(
          code: 'REAL-CODE-1',
          deviceFingerprint: 'fp-1',
        ),
      );
      expect((sentBody?['idempotency_key'] as String).length, 64);
      expect(registration.merchantId, 'mer-server-1');
      expect(registration.role, DeviceRole.writer);
    });

    test(
      'derives the code kind from its prefix and honours explicit overrides',
      () {
        expect(
          ActivationRequest(
            code: 'MBOS-1234',
            deviceName: 'Till',
            deviceFingerprint: 'fp-1',
            platform: 'windows',
          ).kind,
          ActivationCodeKind.operational,
        );
        expect(
          ActivationRequest(
            code: 'OWN-1234',
            deviceName: 'Owner',
            deviceFingerprint: 'fp-1',
            platform: 'windows',
          ).kind,
          ActivationCodeKind.ownerPairing,
        );
        expect(
          ActivationRequest(
            code: 'rep-1234',
            deviceName: 'Replacement',
            deviceFingerprint: 'fp-1',
            platform: 'windows',
          ).kind,
          ActivationCodeKind.replacement,
        );
        final pinned = ActivationRequest(
          code: 'CUSTOM-1',
          deviceName: 'Till',
          deviceFingerprint: 'fp-1',
          platform: 'windows',
          kind: ActivationCodeKind.ownerPairing,
          idempotencyKey: 'fixed-key',
        );
        expect(pinned.kind, ActivationCodeKind.ownerPairing);
        expect(pinned.idempotencyKey, 'fixed-key');
      },
    );

    test('derives a stable device-bound idempotency key across retries', () {
      final first = ActivationRequest(
        code: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        deviceFingerprint: 'fp-1',
        platform: 'windows',
      );
      final retry = ActivationRequest(
        code: ' real-code-1 ',
        deviceName: 'كاشير 2',
        deviceFingerprint: 'fp-1',
        platform: 'windows',
      );
      final otherDevice = ActivationRequest(
        code: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        deviceFingerprint: 'fp-2',
        platform: 'windows',
      );
      final otherCode = ActivationRequest(
        code: 'REAL-CODE-2',
        deviceName: 'كاشير 1',
        deviceFingerprint: 'fp-1',
        platform: 'windows',
      );
      expect(retry.idempotencyKey, first.idempotencyKey);
      expect(otherDevice.idempotencyKey, isNot(first.idempotencyKey));
      expect(otherCode.idempotencyKey, isNot(first.idempotencyKey));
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

    test(
      'a retry of the same device returns the original registration',
      () async {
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
      },
    );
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

    test(
      'server redemption persists server-issued identities atomically',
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
        final audit = await (db.select(db.auditLogs)
              ..where((row) => row.action.equals('device_activated')))
            .getSingle();
        expect(audit.detailsJson, contains('"mode":"production"'));
        expect(audit.detailsJson, isNot(contains('REAL-CODE-1')));
      },
    );

    test(
      'a second device with the same code activates its own database rows',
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
      },
    );

    test(
      'an already activated device refuses redemption without a server call',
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
      },
    );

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

    test('a retry after a lost response reuses the same device-bound idempotency key', () async {
      var attempts = 0;
      final client = _RecordingActivationClient((request) {
        attempts++;
        if (attempts == 1) {
          throw const FormatException('connection lost');
        }
        return ActivationRegistration.fromJson(_registrationPayload());
      });
      final repository = ActivationRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
        client: client,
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
      expect(await db.select(db.devices).get(), isEmpty);
      expect(await db.select(db.merchants).get(), isEmpty);

      await repository.activateDevice(
        activationCode: 'REAL-CODE-1',
        deviceName: 'كاشير 1',
        ownerPin: '1234',
      );

      expect(client.requests, hasLength(2));
      expect(
        client.requests[1].idempotencyKey,
        client.requests[0].idempotencyKey,
      );
      expect(client.requests[1].kind, ActivationCodeKind.operational);
      expect(await db.select(db.devices).get(), hasLength(1));
      expect(await db.select(db.merchants).get(), hasLength(1));
      expect(await db.select(db.users).get(), hasLength(1));
    });

    test(
      'owner pairing persists the owner device role without a writer binding',
      () async {
        final client = _RecordingActivationClient(
          (_) => ActivationRegistration.fromJson(
            _registrationPayload(role: 'owner', writerId: null),
          ),
        );
        final repository = ActivationRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
          client: client,
          deviceFingerprint: () async => 'fp-owner',
        );

        await repository.activateDevice(
          activationCode: 'OWN-PAIR-1',
          deviceName: 'Owner Pad',
          ownerPin: '1234',
        );

        final audit = await (db.select(db.auditLogs)
              ..where((row) => row.action.equals('device_activated')))
            .getSingle();
        final details = jsonDecode(audit.detailsJson!) as Map<String, dynamic>;
        expect(details['mode'], 'production');
        expect(details['role'], 'owner');
        expect(details['writer_id'], isNull);
        expect(details['writer_epoch'], 0);
        expect(client.requests.single.kind, ActivationCodeKind.ownerPairing);
        expect(
          client.requests.single.idempotencyKey,
          isNot(contains('OWN-PAIR-1')),
        );
      },
    );

    test(
      'two-step owner pairing authorizes with server without PIN before local enrollment',
      () async {
        final client = _RecordingActivationClient(
          (_) => ActivationRegistration.fromJson(
            _registrationPayload(role: 'owner', writerId: null),
          ),
        );
        final repository = ActivationRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
          client: client,
          deviceFingerprint: () async => 'fp-owner-2step',
        );

        final registration = await repository.authorizeCode(
          activationCode: 'OWN-PAIR-2STEP',
          deviceName: 'Owner Phone',
        );
        expect(client.requests.single.toJson().containsKey('pin'), isFalse);
        expect(client.requests.single.toJson().containsKey('owner_pin'), isFalse);
        expect(await db.select(db.users).get(), isEmpty);
        expect(await db.select(db.devices).get(), isEmpty);

        await repository.completeLocalEnrollment(
          registration: registration,
          deviceName: 'Owner Phone',
          ownerPin: '7416',
        );
        expect(client.requests, hasLength(1));
        expect(await repository.isDeviceActivated(), isTrue);
        final owner = (await db.select(db.users).get()).single;
        expect(owner.role, 'owner');
        expect(owner.pinHash, isNot('7416'));
      },
    );
  });
}
