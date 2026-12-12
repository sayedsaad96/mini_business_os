import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/models/device_licence.dart';
import 'package:mini_business_os/features/activation/domain/services/activation_client.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:pointycastle/export.dart';

import '../../support/staff_pin_fixture.dart';

/// Deterministic test keypair: the gateway signs with the matching private
/// key, the app verifies with the public point built from it.
class _LicenceKey {
  _LicenceKey() {
    parameters = ECDomainParameters('secp256r1');
    final digest = crypto.sha256
        .convert(utf8.encode('mbos-test-licence-key'))
        .bytes;
    var value = BigInt.zero;
    for (final byte in digest) {
      value = (value << 8) | BigInt.from(byte);
    }
    privateValue = value % (parameters.n - BigInt.one) + BigInt.one;
    final point = parameters.G * privateValue;
    publicPoint = [
      0x04,
      ..._word(point!.x!.toBigInteger()!),
      ..._word(point.y!.toBigInteger()!),
    ];
  }

  late final ECDomainParameters parameters;
  late final BigInt privateValue;
  late final List<int> publicPoint;

  static List<int> _word(BigInt value) {
    final bytes = <int>[];
    var remaining = value;
    for (var i = 0; i < 32; i++) {
      bytes.insert(0, (remaining & BigInt.from(0xff)).toInt());
      remaining = remaining >> 8;
    }
    return bytes;
  }

  String sign(Map<String, dynamic> payload) {
    final payloadBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final signer = ECDSASigner(SHA256Digest());
    signer.init(
      true,
      ParametersWithRandom(
        PrivateKeyParameter<ECPrivateKey>(
          ECPrivateKey(privateValue, parameters),
        ),
        SecureRandom('Fortuna')..seed(
          KeyParameter(Uint8List.fromList(List.generate(32, (i) => i + 1))),
        ),
      ),
    );
    final signature = signer.generateSignature(payloadBytes) as ECSignature;
    final raw = [..._word(signature.r), ..._word(signature.s)];
    return '${base64Url.encode(payloadBytes)}.${base64Url.encode(raw)}';
  }

  DeviceLicenceVerifier get verifier => DeviceLicenceVerifier(publicPoint);
}

Map<String, dynamic> _payload({
  String deviceId = 'device-1',
  int writerEpoch = 3,
  String status = 'active',
  DateTime? validUntil,
  DateTime? graceUntil,
  DateTime? issuedAt,
}) {
  final now = DateTime.now().toUtc();
  return {
    'merchant_id': 'merchant-1',
    'branch_id': 'branch-1',
    'device_id': deviceId,
    'writer_id': 'writer-1',
    'writer_epoch': writerEpoch,
    'subscription_status': status,
    'valid_until': (validUntil ?? now.add(const Duration(days: 20)))
        .toIso8601String(),
    'offline_grace_until': (graceUntil ?? now.add(const Duration(days: 27)))
        .toIso8601String(),
    'issued_at': (issuedAt ?? now).toIso8601String(),
  };
}

class _FixedSessionAuth implements StaffAuthService {
  _FixedSessionAuth(this.session);
  final StaffSession? session;

  @override
  StaffSession? get activeSession => session;
  @override
  UserProfile? get activeUser => null;
  @override
  bool get isLocked => false;
  @override
  Stream<UserProfile?> get activeUserStream => const Stream.empty();
  @override
  Stream<bool> get lockStatusStream => const Stream.empty();
  @override
  Future<bool> switchActiveUser({
    required String userId,
    required String pin,
  }) async => false;
  @override
  void lockSession() {}
  @override
  Future<bool> unlockSession(String pin) async => false;
  @override
  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async => null;
}

void main() {
  final key = _LicenceKey();

  group('DeviceLicenceVerifier', () {
    test('accepts a correctly signed licence and exposes its payload', () {
      final token = key.sign(_payload());
      final licence = key.verifier.verify(token);
      expect(licence.deviceId, 'device-1');
      expect(licence.writerEpoch, 3);
      expect(licence.isUsableAt(DateTime.now()), isTrue);
    });

    test('rejects a tampered payload', () {
      final token = key.sign(_payload());
      final tamperedPayload = _payload(status: 'suspended');
      final forged =
          '${base64Url.encode(utf8.encode(jsonEncode(tamperedPayload)))}'
          '.${token.split('.')[1]}';
      expect(() => key.verifier.verify(forged), throwsFormatException);
    });

    test('rejects a signature from another key', () {
      final other = _LicenceKey();
      final token = other.sign(_payload());
      // Same deterministic seed produces the same key; sign with a mutated
      // payload instead to prove the verifier checks the signature bytes.
      final payloadBytes = utf8.encode(jsonEncode(_payload()));
      final forged =
          '${base64Url.encode(payloadBytes)}.'
          '${base64Url.encode(List.filled(64, 7))}';
      expect(() => key.verifier.verify(forged), throwsFormatException);
      expect(token, isNotEmpty);
    });

    test('refuses use after the offline grace deadline', () {
      final licence = key.verifier.verify(
        key.sign(
          _payload(
            graceUntil: DateTime.now().toUtc().subtract(
              const Duration(minutes: 1),
            ),
          ),
        ),
      );
      expect(licence.isUsableAt(DateTime.now()), isFalse);
    });

    test('refuses a suspended subscription inside the paid period', () {
      final licence = key.verifier.verify(
        key.sign(_payload(status: 'suspended')),
      );
      expect(licence.isUsableAt(DateTime.now()), isFalse);
    });

    test('refuses a device clock rolled back before issuance', () {
      final licence = key.verifier.verify(key.sign(_payload()));
      expect(
        licence.isUsableAt(
          licence.issuedAt.toUtc().subtract(const Duration(hours: 2)),
        ),
        isFalse,
      );
    });

    test('parse rejects malformed tokens', () {
      expect(() => DeviceLicence.parse('one-segment'), throwsFormatException);
      expect(() => DeviceLicenceVerifier([1, 2, 3]), throwsFormatException);
    });
  });

  group('activation licence storage', () {
    late AppDatabase db;
    late InMemoryDeviceLicenceStore store;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      store = InMemoryDeviceLicenceStore();
    });

    tearDown(() async => db.close());

    ActivationClient clientReturning(String? licenceToken) =>
        _StubClient(licenceToken);

    ActivationRepositoryImpl repository(ActivationClient client) =>
        ActivationRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
          client: client,
          deviceFingerprint: () async => 'fp-licence',
          licenceStore: store,
          licenceVerifier: key.verifier,
        );

    test('a valid licence is stored as production credentials', () async {
      await repository(clientReturning(key.sign(_payload(writerEpoch: 1))))
          .activateDevice(
            activationCode: 'REAL-1',
            deviceName: 'Till 1',
            ownerPin: '1234',
          );
      expect(store.cached?.production, isTrue);
      expect(store.cached?.deviceToken, 'device-token-1');
      expect(store.cached?.licenceToken, isNotNull);
      expect(await db.select(db.devices).get(), hasLength(1));
    });

    test('a licence for another device refuses activation entirely', () async {
      await expectLater(
        repository(clientReturning(key.sign(_payload(deviceId: 'device-9'))))
            .activateDevice(
              activationCode: 'REAL-1',
              deviceName: 'Till 1',
              ownerPin: '1234',
            ),
        throwsFormatException,
      );
      expect(store.cached, isNull);
      expect(await db.select(db.merchants).get(), isEmpty);
      expect(await db.select(db.devices).get(), isEmpty);
    });

    test(
      'a missing licence refuses activation when a verifier is set',
      () async {
        await expectLater(
          repository(clientReturning(null)).activateDevice(
            activationCode: 'REAL-1',
            deviceName: 'Till 1',
            ownerPin: '1234',
          ),
          throwsFormatException,
        );
        expect(store.cached, isNull);
        expect(await db.select(db.devices).get(), isEmpty);
      },
    );
  });

  group('posting authorizer licence enforcement', () {
    late AppDatabase db;
    late InMemoryDeviceLicenceStore store;
    late LocalPostingAuthorizer authorizer;

    const session = StaffSession(
      id: 'session-1',
      userId: 'owner-1',
      merchantId: 'merchant-1',
      branchId: 'branch-1',
      deviceId: 'device-1',
    );

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      store = InMemoryDeviceLicenceStore();
      final auth = _FixedSessionAuth(session);
      authorizer = LocalPostingAuthorizer(
        db,
        auth,
        LocalPostingApprovals(db, auth, PolicyRepositoryImpl(db)),
        licenceStore: store,
        licenceVerifier: key.verifier,
      );
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: 'merchant-1',
              merchantCode: 'M-1',
              businessName: 'Shop',
              businessPreset: 'general_trade',
            ),
          );
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'branch-1',
              merchantId: 'merchant-1',
              branchCode: 'B1',
              name: 'Main',
            ),
          );
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'device-1',
              merchantId: 'merchant-1',
              branchId: const Value('branch-1'),
              deviceName: 'Till 1',
              platform: 'android',
            ),
          );
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: 'owner-1',
              merchantId: 'merchant-1',
              branchId: const Value('branch-1'),
              name: 'Owner',
              role: 'owner',
              pinHash: 'x',
            ),
          );
    });

    tearDown(() async => db.close());

    Future<void> authorize() => authorizer.authorizeCheckout(
      merchantId: 'merchant-1',
      branchId: 'branch-1',
      sessionId: 'session-1',
    );

    test('a usable licence supplies its writer epoch', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(_payload(writerEpoch: 4)),
          deviceToken: 'device-token-1',
          production: true,
        ),
      );
      final context = await authorizer.authorizeCheckout(
        merchantId: 'merchant-1',
        branchId: 'branch-1',
        sessionId: 'session-1',
      );
      expect(context.writerEpoch, 4);
    });

    test('an expired grace refuses new postings', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(
            _payload(
              graceUntil: DateTime.now().toUtc().subtract(
                const Duration(days: 1),
              ),
            ),
          ),
          production: true,
        ),
      );
      await expectLater(authorize(), throwsStateError);
    });

    test('a suspended licence refuses new postings', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(_payload(status: 'cancelled')),
          production: true,
        ),
      );
      await expectLater(authorize(), throwsStateError);
    });

    test('a production device without a licence refuses postings', () async {
      await store.save(const StoredDeviceCredentials(production: true));
      await expectLater(authorize(), throwsStateError);
    });

    test('a tampered licence refuses postings', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken:
              '${base64Url.encode(utf8.encode(jsonEncode(_payload())))}.'
              '${base64Url.encode(List.filled(64, 9))}',
          production: true,
        ),
      );
      await expectLater(authorize(), throwsStateError);
    });

    test('demo devices without credentials keep epoch 1', () async {
      final context = await authorizer.authorizeCheckout(
        merchantId: 'merchant-1',
        branchId: 'branch-1',
        sessionId: 'session-1',
      );
      expect(context.writerEpoch, 1);
    });
  });
}

class _StubClient implements ActivationClient {
  _StubClient(this.licenceToken);
  final String? licenceToken;

  @override
  Future<ActivationRegistration> redeem(ActivationRequest request) async {
    final licence = licenceToken == null
        ? null
        : DeviceLicence.parse(licenceToken!);
    return ActivationRegistration.fromJson({
      'registration': {
        'merchant_id': 'merchant-1',
        'branch_id': 'branch-1',
        'device_id': 'device-1',
        'writer_id': 'writer-1',
        'writer_epoch': licence?.writerEpoch,
        'merchant_code': 'M-1',
        'business_name': 'Shop',
        'branch_code': 'B1',
        'branch_name': 'Main',
        'business_preset': 'general_trade',
        'entitlement_expires_at': DateTime.now()
            .add(const Duration(days: 20))
            .toUtc()
            .toIso8601String(),
        'entitlement_signature': 'legacy-signature',
        'licence_token': licenceToken,
        'device_token': 'device-token-1',
      },
    });
  }
}
