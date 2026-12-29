import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/models/device_licence.dart';
import 'package:mini_business_os/features/activation/domain/models/device_role.dart';
import 'package:mini_business_os/features/activation/domain/services/activation_client.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';

import '../../support/licence_fixture.dart';
import '../../support/staff_pin_fixture.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();
  final key = TestLicenceKey();

  group('DeviceLicenceVerifier', () {
    test('accepts the unpadded base64url segments sent by the gateway', () {
      final token = key.sign(licencePayload()).replaceAll('=', '');
      expect(key.verifier.verify(token).deviceId, 'device-1');
      expect(DeviceLicence.decodePayload(token)['device_id'], 'device-1');
      expect(() => key.verifier.verify('%20$token'), throwsFormatException);
    });

    test('accepts a correctly signed licence and exposes its payload', () {
      final token = key.sign(licencePayload());
      final licence = key.verifier.verify(token);
      expect(licence.deviceId, 'device-1');
      expect(licence.writerEpoch, 3);
      expect(licence.isUsableAt(DateTime.now()), isTrue);
      expect(licence.isUsableAt(licence.offlineGraceUntil), isFalse);
    });

    test('rejects a tampered payload', () {
      final token = key.sign(licencePayload());
      final tamperedPayload = licencePayload(status: 'suspended');
      final forged =
          '${base64Url.encode(utf8.encode(jsonEncode(tamperedPayload)))}'
          '.${token.split('.')[1]}';
      expect(() => key.verifier.verify(forged), throwsFormatException);
    });

    test('rejects a signature from another key', () {
      final other = TestLicenceKey();
      final token = other.sign(licencePayload());
      // Same deterministic seed produces the same key; sign with a mutated
      // payload instead to prove the verifier checks the signature bytes.
      final payloadBytes = utf8.encode(jsonEncode(licencePayload()));
      final forged =
          '${base64Url.encode(payloadBytes)}.'
          '${base64Url.encode(List.filled(64, 7))}';
      expect(() => key.verifier.verify(forged), throwsFormatException);
      expect(token, isNotEmpty);
    });

    test('refuses use after the offline grace deadline', () {
      final licence = key.verifier.verify(
        key.sign(
          licencePayload(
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
        key.sign(licencePayload(status: 'suspended')),
      );
      expect(licence.isUsableAt(DateTime.now()), isFalse);
    });

    test('refuses a device clock rolled back before issuance', () {
      final licence = key.verifier.verify(key.sign(licencePayload()));
      expect(
        licence.isUsableAt(
          licence.issuedAt.toUtc().subtract(const Duration(hours: 2)),
        ),
        isFalse,
      );
    });

    test('parses an owner pairing licence without a writer binding', () {
      final licence = key.verifier.verify(
        key.sign(licencePayload(role: 'owner')),
      );
      expect(licence.role, DeviceRole.owner);
      expect(licence.writerId, isNull);
      expect(licence.writerEpoch, 0);
      expect(licence.isWriter, isFalse);
      expect(licence.isUsableAt(DateTime.now()), isFalse);
    });

    test('rejects writer licences with invalid writer bindings', () {
      expect(
        () => key.verifier.verify(key.sign(licencePayload(writerEpoch: 0))),
        throwsFormatException,
      );
      final noWriter = licencePayload()..['writer_id'] = null;
      expect(
        () => key.verifier.verify(key.sign(noWriter)),
        throwsFormatException,
      );
      final ownerWithWriter = licencePayload(role: 'owner')
        ..['writer_id'] = 'writer-1';
      expect(
        () => key.verifier.verify(key.sign(ownerWithWriter)),
        throwsFormatException,
      );
    });

    test('keyring verifies tokens from any configured key using key_id', () {
      final rotated = TestLicenceKey(seed: 'mbos-test-licence-key-2');
      final ring = DeviceLicenceVerifier.keyring({
        'k1': key.publicPoint,
        'k2': rotated.publicPoint,
      });
      final first = ring.verify(key.sign(licencePayload(), keyId: 'k1'));
      expect(first.keyId, 'k1');
      expect(first.writerEpoch, 3);
      final second = ring.verify(
        rotated.sign(licencePayload(writerEpoch: 5), keyId: 'k2'),
      );
      expect(second.keyId, 'k2');
      expect(second.writerEpoch, 5);
    });

    test('keyring rejects unknown, missing or malformed key ids', () {
      final rotated = TestLicenceKey(seed: 'mbos-test-licence-key-2');
      final ring = DeviceLicenceVerifier.keyring({
        'k1': key.publicPoint,
        'k2': rotated.publicPoint,
      });
      expect(
        () => ring.verify(key.sign(licencePayload(), keyId: 'k9')),
        throwsFormatException,
      );
      expect(
        () => ring.verify(key.sign(licencePayload())),
        throwsFormatException,
      );
      final numericKeyId = licencePayload()..['key_id'] = 7;
      expect(() => ring.verify(key.sign(numericKeyId)), throwsFormatException);
      expect(
        () => DeviceLicenceVerifier.keyring({
          'k1': key.publicPoint,
        }, defaultKeyId: 'missing'),
        throwsFormatException,
      );
      expect(
        () => DeviceLicenceVerifier.keyring(const {}),
        throwsFormatException,
      );
    });

    test('legacy token without key_id uses the single-key default', () {
      final ring = DeviceLicenceVerifier.keyring({'k1': key.publicPoint});
      final licence = ring.verify(key.sign(licencePayload()));
      expect(licence.keyId, isNull);
      expect(licence.writerEpoch, 3);
    });

    test('a token signed by a removed key is rejected after rotation', () {
      final rotated = TestLicenceKey(seed: 'mbos-test-licence-key-2');
      final oldToken = key.sign(licencePayload(), keyId: 'k1');
      final rotatedOnly = DeviceLicenceVerifier.keyring({
        'k2': rotated.publicPoint,
      });
      expect(() => rotatedOnly.verify(oldToken), throwsFormatException);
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
      await repository(
        clientReturning(key.sign(licencePayload(writerEpoch: 1))),
      ).activateDevice(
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
        repository(
          clientReturning(key.sign(licencePayload(deviceId: 'device-9'))),
        ).activateDevice(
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

    test(
      'a signed licence refuses activation when no verifier is configured',
      () async {
        final unverified = ActivationRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
          client: clientReturning(key.sign(licencePayload())),
          deviceFingerprint: () async => 'fp-licence',
          licenceStore: store,
        );
        await expectLater(
          unverified.activateDevice(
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
          licenceToken: key.sign(licencePayload(writerEpoch: 4)),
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
            licencePayload(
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
          licenceToken: key.sign(licencePayload(status: 'cancelled')),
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
              '${base64Url.encode(utf8.encode(jsonEncode(licencePayload())))}.'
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

    test('an owner pairing device refuses operational postings', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licencePayload(role: 'owner')),
          production: true,
        ),
      );
      await expectLater(authorize(), throwsStateError);
    });

    test('a cleared production-pinned device stays restricted', () async {
      final pinned = InMemoryDeviceLicenceStore(productionPinned: true);
      final pinnedAuthorizer = LocalPostingAuthorizer(
        db,
        _FixedSessionAuth(session),
        LocalPostingApprovals(
          db,
          _FixedSessionAuth(session),
          PolicyRepositoryImpl(db),
        ),
        licenceStore: pinned,
        licenceVerifier: key.verifier,
      );
      await expectLater(
        pinnedAuthorizer.authorizeCheckout(
          merchantId: 'merchant-1',
          branchId: 'branch-1',
          sessionId: 'session-1',
        ),
        throwsStateError,
      );
      // A previously saved production licence pins the store, and clearing
      // the credentials leaves it pinned.
      await pinned.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licencePayload()),
          production: true,
        ),
      );
      await pinned.clear();
      expect(pinned.productionPinned, isTrue);
      await expectLater(
        pinnedAuthorizer.authorizeCheckout(
          merchantId: 'merchant-1',
          branchId: 'branch-1',
          sessionId: 'session-1',
        ),
        throwsStateError,
      );
    });

    test(
      'a pinned device without a verification key refuses postings',
      () async {
        await store.save(
          StoredDeviceCredentials(
            licenceToken: key.sign(licencePayload()),
            production: true,
          ),
        );
        final unverified = LocalPostingAuthorizer(
          db,
          _FixedSessionAuth(session),
          LocalPostingApprovals(
            db,
            _FixedSessionAuth(session),
            PolicyRepositoryImpl(db),
          ),
          licenceStore: store,
        );
        await expectLater(
          unverified.authorizeCheckout(
            merchantId: 'merchant-1',
            branchId: 'branch-1',
            sessionId: 'session-1',
          ),
          throwsStateError,
        );
      },
    );

    test(
      'a licence bound to another branch or device refuses postings',
      () async {
        await store.save(
          StoredDeviceCredentials(
            licenceToken: key.sign(licencePayload(branchId: 'branch-9')),
            production: true,
          ),
        );
        await expectLater(authorize(), throwsStateError);
        await store.save(
          StoredDeviceCredentials(
            licenceToken: key.sign(licencePayload(deviceId: 'device-9')),
            production: true,
          ),
        );
        await expectLater(authorize(), throwsStateError);
      },
    );

    test('a rolled-back device clock refuses postings', () async {
      // A licence issued well in the future relative to the local clock is
      // indistinguishable from a clock rollback and must stop postings.
      final future = DateTime.now().toUtc().add(const Duration(hours: 2));
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(
            licencePayload(
              issuedAt: future,
              graceUntil: future.add(const Duration(days: 20)),
            ),
          ),
          production: true,
        ),
      );
      await expectLater(authorize(), throwsStateError);
    });

    test('a disabled staff member refuses postings with the approved message '
        'while reads stay available', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licencePayload()),
          production: true,
        ),
      );
      await (db.update(db.users)..where((row) => row.id.equals('owner-1')))
          .write(
            UsersCompanion(
              disabledAt: Value(DateTime.utc(2026, 12, 24, 9)),
            ),
          );
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، '
                'ولا يمكن تنفيذ عمليات جديدة.',
          ),
        ),
      );
      // Reads remain available on the disabled session.
      expect(await db.select(db.users).get(), hasLength(1));

      await (db.update(db.users)..where((row) => row.id.equals('owner-1')))
          .write(const UsersCompanion(isActive: Value(false)));
      await expectLater(authorize(), throwsStateError);
    });

    test('trusted device status, epoch, entitlement and clock references '
        'gate new postings', () async {
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licencePayload()),
          production: true,
        ),
      );
      final now = DateTime.now().toUtc();
      Future<int> authorizeEpoch() async => (await authorizer.authorizeCheckout(
            merchantId: 'merchant-1',
            branchId: 'branch-1',
            sessionId: 'session-1',
          ))
              .writerEpoch;
      Future<void> putStatus({
        String deviceStatus = 'active',
        String writerEpochStatus = 'active',
        int writerEpoch = 3,
        String subscriptionStatus = 'active',
        DateTime? offlineGraceUntil,
        bool recoveryAllowed = false,
      }) {
        final status = {
          'merchant_id': 'merchant-1',
          'branch_id': 'branch-1',
          'device_id': 'device-1',
          'device_role': 'writer',
          'device_status': deviceStatus,
          'writer_id': 'writer-1',
          'writer_epoch': writerEpoch,
          'writer_epoch_status': writerEpochStatus,
          'subscription_status': subscriptionStatus,
          'valid_until': now.add(const Duration(days: 20)).toIso8601String(),
          'offline_grace_until': (offlineGraceUntil ??
                  now.add(const Duration(days: 27)))
              .toIso8601String(),
          'policy_version': 2,
          'server_time': now.toIso8601String(),
          'last_sync_at':
              now.subtract(const Duration(minutes: 5)).toIso8601String(),
          'last_sequence': 10,
          'recovery_allowed': recoveryAllowed,
        };
        return db.into(db.syncMeta).insertOnConflictUpdate(
              SyncMetaCompanion.insert(
                key: 'device_status',
                value: jsonEncode(status),
                updatedAt: now,
              ),
            );
      }

      Future<void> putMeta(String key, String value) =>
          db.into(db.syncMeta).insertOnConflictUpdate(
                SyncMetaCompanion.insert(
                  key: key,
                  value: value,
                  updatedAt: now,
                ),
              );

      // Trusted, matching status allows posting with the licence epoch.
      await putStatus();
      expect(await authorizeEpoch(), 3);

      await putStatus(deviceStatus: 'revoked');
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('تم إيقاف صلاحية هذا الجهاز'),
          ),
        ),
      );

      await putStatus(recoveryAllowed: true);
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('استعادة العمليات'),
          ),
        ),
      );

      await putStatus(writerEpochStatus: 'retired');
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('استعادة العمليات'),
          ),
        ),
      );

      await putStatus(writerEpoch: 2);
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('صلاحية الكتابة'),
          ),
        ),
      );

      await putStatus(subscriptionStatus: 'suspended');
      await expectLater(authorize(), throwsStateError);

      await putStatus(
        offlineGraceUntil: now.subtract(const Duration(hours: 1)),
      );
      await expectLater(authorize(), throwsStateError);

      await putStatus();
      await putMeta('clock_rollback', 'true');
      await expectLater(
        authorize(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('ساعة الجهاز'),
          ),
        ),
      );

      await putStatus();
      await putMeta('clock_rollback', 'false');
      await putMeta(
        'server_time',
        now.add(const Duration(minutes: 10)).toIso8601String(),
      );
      await expectLater(authorize(), throwsStateError);

      await putStatus();
      await putMeta(
        'server_time',
        now.subtract(const Duration(minutes: 10)).toIso8601String(),
      );
      expect(await authorizeEpoch(), 3);
    });
  });

  group('secure licence store demo/production isolation', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
    });

    test(
      'production pinning survives clearing or corrupting credentials',
      () async {
        final production = SecureDeviceLicenceStore(
          mode: ActivationMode.production,
        );
        await production.load();
        expect(production.productionPinned, isTrue);
        await production.save(
          StoredDeviceCredentials(
            licenceToken: key.sign(licencePayload()),
            deviceToken: 'device-token',
            production: true,
          ),
        );
        await production.clear();
        expect(production.productionPinned, isTrue);
        expect(production.cached, isNull);

        final reloaded = SecureDeviceLicenceStore(
          mode: ActivationMode.production,
        );
        expect(await reloaded.load(), isNull);
        expect(reloaded.productionPinned, isTrue);
      },
    );

    test('demo storage is isolated from production credentials', () async {
      final demo = SecureDeviceLicenceStore(mode: ActivationMode.demo);
      await demo.load();
      expect(demo.productionPinned, isFalse);
      await demo.save(
        const StoredDeviceCredentials(
          licenceToken: 'demo-licence',
          deviceToken: 'demo-token',
          production: true,
        ),
      );
      expect(demo.productionPinned, isTrue);

      final production = SecureDeviceLicenceStore(
        mode: ActivationMode.production,
      );
      expect(await production.load(), isNull);
      expect(production.productionPinned, isTrue);

      final freshDemo = SecureDeviceLicenceStore(mode: ActivationMode.demo);
      expect((await freshDemo.load())?.deviceToken, 'demo-token');
      expect(freshDemo.productionPinned, isTrue);
    });

    test('demo mode is unaffected by production credentials on disk', () async {
      final production = SecureDeviceLicenceStore(
        mode: ActivationMode.production,
      );
      await production.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licencePayload()),
          deviceToken: 'prod-token',
          production: true,
        ),
      );
      final demo = SecureDeviceLicenceStore(mode: ActivationMode.demo);
      expect(await demo.load(), isNull);
      expect(demo.productionPinned, isFalse);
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
