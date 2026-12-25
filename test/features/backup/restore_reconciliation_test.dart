import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_package_validation.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/domain/models/branch_watermark.dart';
import 'package:mini_business_os/features/sync/domain/models/device_sync_status.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_delta.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_remote_update.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_result.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:mini_business_os/features/sync/domain/services/cloud_sync_client.dart';

import '../../support/licence_fixture.dart';

class _StubStaffAuth implements StaffAuthService {
  _StubStaffAuth(this.session, this.user);

  final StaffSession session;
  final UserProfile user;

  @override
  UserProfile? get activeUser => user;
  @override
  StaffSession? get activeSession => session;
  @override
  Stream<UserProfile?> get activeUserStream => Stream.value(user);
  @override
  bool get isLocked => false;
  @override
  Stream<bool> get lockStatusStream => Stream.value(false);
  @override
  void lockSession() {}
  @override
  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async => null;
  @override
  Future<bool> switchActiveUser({
    required String userId,
    required String pin,
  }) async => false;
  @override
  Future<bool> unlockSession(String pin) async => false;
}

class _ReconcileCloudClient
    implements
        CloudSyncClient,
        PostingBundleTransport,
        DeviceStatusClient,
        WatermarkClient,
        PagedDeltaClient,
        RecoveryTransport {
  _ReconcileCloudClient({
    required this.status,
    required this.watermark,
    this.controlUpdates = const [],
    this.postingUpdates = const [],
  });

  final DeviceSyncStatus status;
  final BranchWatermark watermark;
  final List<SyncRemoteUpdate> controlUpdates;
  final List<SyncRemoteUpdate> postingUpdates;
  final pushedLive = <SyncEvent>[];
  final pushedRecovery = <SyncEvent>[];

  @override
  bool get supportsPostingBundles => true;
  @override
  Future<bool> checkConnection() async => true;
  @override
  Future<DeviceSyncStatus?> fetchDeviceStatus() async => status;
  @override
  Future<BranchWatermark?> fetchBranchWatermark() async => watermark;

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) => pullDeltaPage(
    merchantId: merchantId,
    branchId: branchId,
    after: after,
    scope: scope,
  );

  @override
  Future<SyncDelta> pullDeltaPage({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    if (after != null) return SyncDelta(updates: const [], nextCursor: after);
    final updates = scope == SyncScope.control
        ? controlUpdates
        : postingUpdates;
    return SyncDelta(
      updates: updates,
      nextCursor: updates.isEmpty ? null : '${scope.wireValue}-cursor-1',
    );
  }

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    pushedLive.addAll(events);
    return SyncPushResult(successfulEventIds: events.map((e) => e.id).toList());
  }

  @override
  Future<SyncPushResult> pushRecoveryEvents(List<SyncEvent> events) async {
    pushedRecovery.addAll(events);
    return SyncPushResult(successfulEventIds: events.map((e) => e.id).toList());
  }
}

void main() {
  late AppDatabase db;
  late BackupSerializer serializer;
  late BackupDeserializer deserializer;
  const merchant = 'reconciliation-merchant';
  const branch = 'reconciliation-branch';

  Future<void> addMerchant(String id) async {
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: id,
            merchantCode: id,
            businessName: id,
            businessPreset: 'general_trade',
          ),
        );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    serializer = BackupSerializer(db);
    deserializer = BackupDeserializer.forTesting(db);
    await addMerchant(merchant);
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branch,
            merchantId: merchant,
            branchCode: 'BR1',
            name: 'فرع الاختبار',
          ),
        );
  });

  Future<void> addEvent(String id) async {
    await db
        .into(db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: id,
            merchantId: merchant,
            branchId: const Value(branch),
            entityType: 'posting_bundle',
            entityId: 'transaction-$id',
            operation: 'insert',
            payload: '{"document":"$id"}',
            createdAt: DateTime.utc(2026, 1, 2),
          ),
        );
  }

  tearDown(() => db.close());

  test(
    'exports posting state and protects it against a stale restore',
    () async {
      await addEvent('original');
      await db
          .into(db.postingReceipts)
          .insert(
            PostingReceiptsCompanion.insert(
              merchantId: merchant,
              transactionId: 'transaction-original',
              branchId: branch,
              deviceId: 'device',
              writerEpoch: 3,
              actorId: 'reviewer',
              action: 'sale',
              payloadHash: 'request-hash',
              eventId: 'original',
            ),
          );
      await db
          .into(db.postingDeviceSequences)
          .insert(
            PostingDeviceSequencesCompanion.insert(
              merchantId: merchant,
              deviceId: 'device',
              writerEpoch: 3,
              lastSequence: 9,
            ),
          );
      await db
          .into(db.documentCounters)
          .insert(
            DocumentCountersCompanion.insert(
              merchantId: merchant,
              branchId: branch,
              documentType: 'sale',
              writerEpoch: 3,
              lastNumber: 23,
            ),
          );
      await db
          .into(db.issuedDocumentNumbers)
          .insert(
            IssuedDocumentNumbersCompanion.insert(
              merchantId: merchant,
              number: 'SALE-23',
              documentType: 'sale',
              documentId: 'sale-1',
              transactionId: 'transaction-original',
              position: 0,
            ),
          );

      final snapshot = await serializer.serialize(
        merchantId: merchant,
        branchId: branch,
      );
      expect(snapshot.data.keys, unorderedEquals(backupPortableTables));
      expect(snapshot.data['syncOutbox']!.single['id'], 'original');
      expect(snapshot.data['postingReceipts']!.single['eventId'], 'original');
      expect(
        snapshot.data['postingDeviceSequences']!.single['lastSequence'],
        9,
      );
      expect(snapshot.data['documentCounters']!.single['lastNumber'], 23);
      expect(
        snapshot.data['issuedDocumentNumbers']!.single['number'],
        'SALE-23',
      );
      await deserializer.restore(snapshot);
      await addEvent('newer');

      await expectLater(deserializer.restore(snapshot), throwsStateError);
      expect(
        (await db.select(db.syncOutbox).get()).map((row) => row.id),
        unorderedEquals(['original', 'newer']),
      );
      expect((await db.select(db.documentCounters).getSingle()).lastNumber, 23);
      expect((await db.select(db.branches).getSingle()).name, 'فرع الاختبار');
    },
  );

  test(
    'a missing table or a second tenant prevents any live replacement',
    () async {
      final snapshot = await serializer.serialize(merchantId: merchant);
      final data = {...snapshot.data}..remove('expenses');
      final incomplete = BackupPackage(
        manifest: BackupManifest.fromJson({
          ...snapshot.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(data),
          'entityCounts': {...snapshot.manifest.entityCounts}
            ..remove('expenses'),
        }),
        data: data,
      );
      await expectLater(deserializer.restore(incomplete), throwsStateError);
      await addMerchant('other-merchant');
      await expectLater(deserializer.restore(snapshot), throwsStateError);
      expect(
        (await db.select(db.merchants).get()).map((row) => row.id),
        unorderedEquals([merchant, 'other-merchant']),
      );
    },
  );

  test(
    'saving the same snapshot twice preserves two distinct encrypted files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'mbos-encrypted-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final snapshot = await serializer.serialize(merchantId: merchant);
      final repository = BackupRepositoryImpl(serializer, deserializer);

      final paths = await Future.wait(
        List.generate(
          2,
          (_) => repository.saveBackupToFile(
            snapshot,
            passphrase: 'a test recovery phrase',
            customDirectory: directory.path,
          ),
        ),
      );
      expect(paths.toSet(), hasLength(2));
      final first = await File(paths.first).readAsString();
      final second = await File(paths.last).readAsString();
      expect(first, isNot(second));
      expect(first, isNot(contains('فرع الاختبار')));
      expect(second, isNot(contains('فرع الاختبار')));
    },
  );

  group('A4 cloud restore reconciliation', () {
    const deviceId = 'device-a4';
    const userId = 'owner-a4';
    const sessionId = 'session-a4';
    const writerId = 'writer-a4';
    final licenceKey = TestLicenceKey();

    Future<
      ({
        BackupRepositoryImpl backupRepo,
        LocalPostingAuthorizer authorizer,
        InMemoryDeviceLicenceStore licenceStore,
        ConnectivityService connectivity,
        StaffSession session,
      })
    >
    seedCloudDevice() async {
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: deviceId,
              merchantId: merchant,
              branchId: const Value(branch),
              deviceName: 'POS A4',
              platform: 'windows',
            ),
          );
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: userId,
              merchantId: merchant,
              branchId: const Value(branch),
              name: 'المالك',
              role: 'owner',
              pinHash:
                  'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            ),
          );
      final user = UserProfile(
        id: userId,
        merchantId: merchant,
        branchId: branch,
        name: 'المالك',
        role: UserRole.owner,
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
      );
      final session = StaffSession(
        id: sessionId,
        userId: userId,
        merchantId: merchant,
        branchId: branch,
        deviceId: deviceId,
      );
      final licenceStore = InMemoryDeviceLicenceStore();
      await licenceStore.save(
        StoredDeviceCredentials(
          licenceToken: licenceKey.sign(
            licencePayload(
              merchantId: merchant,
              branchId: branch,
              deviceId: deviceId,
              writerId: writerId,
              writerEpoch: 2,
            ),
          ),
          deviceToken: 'dev-token-a4',
          production: true,
        ),
      );
      final auth = _StubStaffAuth(session, user);
      final approvals = LocalPostingApprovals(
        db,
        auth,
        PolicyRepositoryImpl(db),
      );
      final authorizer = LocalPostingAuthorizer(
        db,
        auth,
        approvals,
        licenceStore: licenceStore,
        licenceVerifier: licenceKey.verifier,
      );
      final connectivity = ConnectivityService(autoStart: false);
      addTearDown(connectivity.dispose);
      final backupRepo = BackupRepositoryImpl(serializer, deserializer, db: db);
      return (
        backupRepo: backupRepo,
        authorizer: authorizer,
        licenceStore: licenceStore,
        connectivity: connectivity,
        session: session,
      );
    }

    String hex(String value) => utf8
        .encode(value)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();

    DeviceSyncStatus status({
      String deviceStatus = 'active',
      String epochStatus = 'active',
      int epoch = 2,
      int lastSequence = 5,
      bool recoveryAllowed = false,
    }) => DeviceSyncStatus(
      merchantId: merchant,
      branchId: branch,
      deviceId: deviceId,
      deviceRole: 'writer',
      deviceStatus: deviceStatus,
      writerId: writerId,
      writerEpoch: epoch,
      writerEpochStatus: epochStatus,
      subscriptionStatus: 'active',
      validUntil: DateTime.now().toUtc().add(const Duration(days: 30)),
      offlineGraceUntil: DateTime.now().toUtc().add(const Duration(days: 37)),
      policyVersion: 1,
      serverTime: DateTime.now().toUtc(),
      lastSyncAt: DateTime.now().toUtc(),
      lastSequence: lastSequence,
      recoveryAllowed: recoveryAllowed,
    );

    BranchWatermark watermark({
      String deviceStatus = 'active',
      String epochStatus = 'active',
      int epoch = 2,
      int serverLastSequence = 5,
    }) => BranchWatermark(
      merchantId: merchant,
      branchId: branch,
      deviceId: deviceId,
      deviceStatus: deviceStatus,
      writerId: writerId,
      writerEpoch: epoch,
      writerEpochStatus: epochStatus,
      serverLastSequence: serverLastSequence,
      branchLastSequence: serverLastSequence,
      policyVersion: 1,
      serverTime: DateTime.now().toUtc(),
    );

    test(
      'rejects wrong branch, wrong passphrase, and corrupt encrypted payload',
      () async {
        final ctx = await seedCloudDevice();
        final dir = await Directory.systemTemp.createTemp('mbos-a4-inspect-');
        addTearDown(() => dir.delete(recursive: true));
        final snapshot = await serializer.serialize(
          merchantId: merchant,
          branchId: branch,
        );
        final savedPath = await ctx.backupRepo.saveBackupToFile(
          snapshot,
          passphrase: 'correct recovery phrase',
          customDirectory: dir.path,
        );
        final content = await File(savedPath).readAsString();

        final wrongBranch = await ctx.backupRepo.inspectBackupPayload(
          content,
          currentMerchantId: merchant,
          currentBranchId: 'other-branch',
          passphrase: 'correct recovery phrase',
        );
        expect(wrongBranch.isBranchMatch, isFalse);
        expect(wrongBranch.canRestore, isFalse);

        final wrongPassphrase = await ctx.backupRepo.inspectBackupPayload(
          content,
          currentMerchantId: merchant,
          currentBranchId: branch,
          passphrase: 'wrong recovery phrase!!',
        );
        expect(wrongPassphrase.isValid, isFalse);
        expect(wrongPassphrase.canRestore, isFalse);

        final corrupted = await ctx.backupRepo.inspectBackupPayload(
          content.replaceFirst('ciphertext', 'broken'),
          currentMerchantId: merchant,
          currentBranchId: branch,
          passphrase: 'correct recovery phrase',
        );
        expect(corrupted.isValid, isFalse);
        expect(corrupted.canRestore, isFalse);
      },
    );

    test(
      'manifest captures active device, writer epoch, and last sequence',
      () async {
        await seedCloudDevice();
        await db
            .into(db.postingDeviceSequences)
            .insert(
              PostingDeviceSequencesCompanion.insert(
                merchantId: merchant,
                deviceId: deviceId,
                writerEpoch: 2,
                lastSequence: 14,
              ),
            );
        final snapshot = await serializer.serialize(
          merchantId: merchant,
          branchId: branch,
        );
        expect(snapshot.manifest.deviceId, deviceId);
        expect(snapshot.manifest.writerEpoch, 2);
        expect(snapshot.manifest.lastDeviceSequence, 14);
        final roundtrip = BackupManifest.fromJson(snapshot.manifest.toJson());
        expect(roundtrip, snapshot.manifest);
      },
    );

    test(
      'cloud-linked restore enforces read-only gate until online reconciliation deduplicates, advances counters, and unlocks posting',
      () async {
        final ctx = await seedCloudDevice();
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: 'ev-acked',
                merchantId: merchant,
                branchId: const Value(branch),
                entityType: postingBundleEntityType,
                entityId: 'tx-acked',
                operation: 'insert',
                payload: jsonEncode({
                  'event_id': 'ev-acked',
                  'payload_hash': 'hash-acked',
                  'device_id': deviceId,
                  'writer_epoch': 2,
                  'device_sequence': 3,
                }),
                createdAt: DateTime.utc(2026, 1, 2),
              ),
            );
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: 'ev-pending',
                merchantId: merchant,
                branchId: const Value(branch),
                entityType: postingBundleEntityType,
                entityId: 'tx-pending',
                operation: 'insert',
                payload: jsonEncode({
                  'event_id': 'ev-pending',
                  'payload_hash': 'hash-pending',
                  'device_id': deviceId,
                  'writer_epoch': 2,
                  'device_sequence': 4,
                }),
                createdAt: DateTime.utc(2026, 1, 3),
              ),
            );

        final snapshot = await serializer.serialize(
          merchantId: merchant,
          branchId: branch,
        );
        await deserializer.restore(
          snapshot,
          requireCloudReconciliation: true,
        );
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);

        // Posting must be refused while reconciliation is pending.
        await expectLater(
          ctx.authorizer.authorizeCheckout(
            merchantId: merchant,
            branchId: branch,
            sessionId: ctx.session.id,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('المصالحة السحابية'),
            ),
          ),
        );

        final docNumber = 'P-${hex(branch)}-${hex('sale')}-2-17';
        final client = _ReconcileCloudClient(
          status: status(lastSequence: 5),
          watermark: watermark(serverLastSequence: 5),
          postingUpdates: [
            SyncRemoteUpdate(
              id: 'ev-acked',
              entityType: 'sale.checkout',
              entityId: 'tx-acked',
              action: 'upsert',
              data: {
                'event_id': 'ev-acked',
                'payload_hash': 'hash-acked',
                'device_id': deviceId,
                'writer_epoch': 2,
                'device_sequence': 5,
                'documents': [
                  {
                    'document_type': 'sale',
                    'document_id': 'sale-17',
                    'number': docNumber,
                  },
                ],
              },
              timestamp: DateTime.utc(2026, 1, 4),
            ),
          ],
          controlUpdates: [
            SyncRemoteUpdate(
              id: 'ctrl-imp-1',
              entityType: 'recovery_import',
              entityId: 'rec-ev-1',
              action: 'upsert',
              data: const {
                'recovery_event_id': 'rec-ev-1',
                'compensating_event_id': 'cmp-1',
                'source_device_id': 'old-dev',
                'source_epoch': 1,
              },
              timestamp: DateTime.utc(2026, 1, 4),
            ),
          ],
        );
        final syncRepo = SyncRepositoryImpl(
          db,
          client,
          ctx.connectivity,
          licenceStore: ctx.licenceStore,
          licenceVerifier: licenceKey.verifier,
        );

        final result = await syncRepo.syncAll(
          merchantId: merchant,
          branchId: branch,
        );
        expect(result.errorMessage, isNull);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isFalse);
        // Only the genuinely unacknowledged event should be pushed live.
        expect(client.pushedLive.map((e) => e.id).toList(), ['ev-pending']);
        final ackedRow = await (db.select(db.syncOutbox)
              ..where((row) => row.id.equals('ev-acked')))
            .getSingle();
        expect(ackedRow.status, 'synced');
        final seq = await (db.select(db.postingDeviceSequences)
              ..where((row) => row.deviceId.equals(deviceId)))
            .getSingle();
        expect(seq.lastSequence, 5);
        final counter = await (db.select(db.documentCounters)
              ..where(
                (row) =>
                    row.merchantId.equals(merchant) &
                    row.branchId.equals(branch) &
                    row.documentType.equals('sale') &
                    row.writerEpoch.equals(2),
              ))
            .getSingle();
        expect(counter.lastNumber, 17);

        // recovery_import control metadata persisted idempotently.
        final recMeta = await (db.select(db.syncMeta)
              ..where((row) => row.key.equals('recovery_import:$merchant:rec-ev-1')))
            .getSingleOrNull();
        expect(recMeta, isNotNull);
        expect(recMeta!.value, contains('cmp-1'));

        // Now posting resumes cleanly.
        final postingCtx = await ctx.authorizer.authorizeCheckout(
          merchantId: merchant,
          branchId: branch,
          sessionId: ctx.session.id,
        );
        expect(postingCtx.writerEpoch, 2);
      },
    );

    test(
      'payload hash conflict during reconciliation keeps read-only gate locked',
      () async {
        final ctx = await seedCloudDevice();
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: 'ev-conflict',
                merchantId: merchant,
                branchId: const Value(branch),
                entityType: postingBundleEntityType,
                entityId: 'tx-conflict',
                operation: 'insert',
                payload: jsonEncode({
                  'event_id': 'ev-conflict',
                  'payload_hash': 'local-hash',
                  'device_id': deviceId,
                  'writer_epoch': 2,
                  'device_sequence': 1,
                }),
                createdAt: DateTime.utc(2026, 1, 2),
              ),
            );
        final snapshot = await serializer.serialize(
          merchantId: merchant,
          branchId: branch,
        );
        await deserializer.restore(
          snapshot,
          requireCloudReconciliation: true,
        );
        final client = _ReconcileCloudClient(
          status: status(lastSequence: 1),
          watermark: watermark(serverLastSequence: 1),
          postingUpdates: [
            SyncRemoteUpdate(
              id: 'ev-conflict',
              entityType: 'sale.checkout',
              entityId: 'tx-conflict',
              action: 'upsert',
              data: const {
                'event_id': 'ev-conflict',
                'payload_hash': 'different-server-hash',
                'device_id': deviceId,
                'writer_epoch': 2,
                'device_sequence': 1,
              },
              timestamp: DateTime.utc(2026, 1, 3),
            ),
          ],
        );
        final syncRepo = SyncRepositoryImpl(
          db,
          client,
          ctx.connectivity,
          licenceStore: ctx.licenceStore,
          licenceVerifier: licenceKey.verifier,
        );
        final result = await syncRepo.syncAll(
          merchantId: merchant,
          branchId: branch,
        );
        expect(result.errorMessage, isNotNull);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
        expect(client.pushedLive, isEmpty);
        final row = await (db.select(db.syncOutbox)
              ..where((tbl) => tbl.id.equals('ev-conflict')))
            .getSingle();
        expect(row.status, 'failed');
        expect(row.lastError, contains('event_identity_conflict'));
      },
    );

    test(
      'retired writer stays locked after restore and routes outbox to quarantine recovery',
      () async {
        final ctx = await seedCloudDevice();
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: 'ev-retired',
                merchantId: merchant,
                branchId: const Value(branch),
                entityType: postingBundleEntityType,
                entityId: 'tx-retired',
                operation: 'insert',
                payload: jsonEncode({
                  'event_id': 'ev-retired',
                  'payload_hash': 'hash-retired',
                  'device_id': deviceId,
                  'writer_epoch': 2,
                  'device_sequence': 1,
                }),
                createdAt: DateTime.utc(2026, 1, 2),
              ),
            );
        final snapshot = await serializer.serialize(
          merchantId: merchant,
          branchId: branch,
        );
        await deserializer.restore(
          snapshot,
          requireCloudReconciliation: true,
        );
        final client = _ReconcileCloudClient(
          status: status(
            deviceStatus: 'replaced',
            epochStatus: 'retired',
            recoveryAllowed: true,
          ),
          watermark: watermark(
            deviceStatus: 'replaced',
            epochStatus: 'retired',
          ),
        );
        final syncRepo = SyncRepositoryImpl(
          db,
          client,
          ctx.connectivity,
          licenceStore: ctx.licenceStore,
          licenceVerifier: licenceKey.verifier,
        );
        final result = await syncRepo.syncAll(
          merchantId: merchant,
          branchId: branch,
        );
        expect(result.errorMessage, isNull);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
        expect(client.pushedLive, isEmpty);
        expect(client.pushedRecovery.map((e) => e.id).toList(), ['ev-retired']);
      },
    );
  });
}
