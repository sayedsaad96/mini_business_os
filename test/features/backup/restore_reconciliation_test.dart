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

typedef _SeededCloudDevice = ({
  BackupRepositoryImpl backupRepo,
  LocalPostingAuthorizer authorizer,
  InMemoryDeviceLicenceStore licenceStore,
  ConnectivityService connectivity,
  StaffSession session,
});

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

// Serving the branch posting log page by page lets the completeness
// checks below be exercised across cursors, failures and the page cap.
class _PagedLogClient
    implements
        CloudSyncClient,
        PostingBundleTransport,
        DeviceStatusClient,
        WatermarkClient,
        PagedDeltaClient,
        RecoveryTransport {
  _PagedLogClient({
    required this.status,
    required this.watermark,
    this.pages = const [],
    this.endless = false,
    this.failOnCursor,
  });

  final DeviceSyncStatus status;
  final BranchWatermark watermark;

  /// Posting log pages in delivery order; the page after the last one is
  /// empty, which is how the server signals the end of the log.
  final List<List<SyncRemoteUpdate>> pages;

  /// Never ends the log: every request returns one known event and a new
  /// cursor, so only the page cap can stop the pull.
  final bool endless;

  /// Drops the connection when this cursor is requested.
  final String? failOnCursor;
  final pushedLive = <SyncEvent>[];
  final requestedCursors = <String?>[];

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
    if (scope == SyncScope.control) {
      return SyncDelta(updates: const [], nextCursor: null);
    }
    requestedCursors.add(after);
    if (after != null && after == failOnCursor) {
      throw StateError('connection dropped');
    }
    final index = after == null ? 0 : int.parse(after.substring(1)) + 1;
    if (endless) {
      // The same locally known event every time, so an unproven log length
      // is the only reason the reconciliation can refuse to unlock.
      return SyncDelta(
        updates: [_endlessBundle('ev-endless-0')],
        nextCursor: 'p$index',
      );
    }
    if (index >= pages.length) {
      return SyncDelta(updates: const [], nextCursor: after);
    }
    return SyncDelta(updates: pages[index], nextCursor: 'p$index');
  }

  SyncRemoteUpdate _endlessBundle(String id) => SyncRemoteUpdate(
    id: id,
    entityType: 'expense.record',
    entityId: 'tx-$id',
    action: 'upsert',
    data: {'event_id': id, 'payload_hash': 'hash-$id'},
    timestamp: DateTime.utc(2026, 1, 4),
  );

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    pushedLive.addAll(events);
    return SyncPushResult(successfulEventIds: events.map((e) => e.id).toList());
  }

  @override
  Future<SyncPushResult> pushRecoveryEvents(List<SyncEvent> events) async {
    throw StateError('an active writer must not use recovery intake');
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
              pinHash: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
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
      String? lastEvent,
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
      branchLastEventId: lastEvent ?? "ev-$serverLastSequence",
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

    test('cloud-linked restore enforces read-only gate until online reconciliation deduplicates, advances counters, and unlocks posting', () async {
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
      await deserializer.restore(snapshot, requireCloudReconciliation: true);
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
        watermark: watermark(serverLastSequence: 5, lastEvent: 'ev-acked'),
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
      final ackedRow = await (db.select(
        db.syncOutbox,
      )..where((row) => row.id.equals('ev-acked'))).getSingle();
      expect(ackedRow.status, 'synced');
      final seq = await (db.select(
        db.postingDeviceSequences,
      )..where((row) => row.deviceId.equals(deviceId))).getSingle();
      expect(seq.lastSequence, 5);
      final counter =
          await (db.select(db.documentCounters)..where(
                (row) =>
                    row.merchantId.equals(merchant) &
                    row.branchId.equals(branch) &
                    row.documentType.equals('sale') &
                    row.writerEpoch.equals(2),
              ))
              .getSingle();
      expect(counter.lastNumber, 17);

      // recovery_import control metadata persisted idempotently.
      final recMeta =
          await (db.select(db.syncMeta)..where(
                (row) => row.key.equals('recovery_import:$merchant:rec-ev-1'),
              ))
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
    });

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
        await deserializer.restore(snapshot, requireCloudReconciliation: true);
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
        final row = await (db.select(
          db.syncOutbox,
        )..where((tbl) => tbl.id.equals('ev-conflict'))).getSingle();
        expect(row.status, 'failed');
        expect(row.lastError, contains('event_identity_conflict'));
      },
    );

    test('retired writer stays locked after restore and routes outbox to quarantine recovery', () async {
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
      await deserializer.restore(snapshot, requireCloudReconciliation: true);
      final client = _ReconcileCloudClient(
        status: status(
          deviceStatus: 'replaced',
          epochStatus: 'retired',
          recoveryAllowed: true,
        ),
        watermark: watermark(deviceStatus: 'replaced', epochStatus: 'retired'),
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
    });

    SyncRemoteUpdate bundle(String eventId, String hash, int sequence) =>
        SyncRemoteUpdate(
          id: eventId,
          entityType: 'sale.checkout',
          entityId: 'tx-$eventId',
          action: 'upsert',
          data: {
            'event_id': eventId,
            'request_hash': 'request-server-only',
            'payload_hash': hash,
            'device_id': deviceId,
            'writer_epoch': 2,
            'device_sequence': sequence,
            'documents': [
              {
                'document_type': 'sale',
                'document_id': 'sale-17',
                'number': 'P-${hex(branch)}-${hex('sale')}-2-17',
              },
            ],
          },
          timestamp: DateTime.utc(2026, 1, 4),
        );

    Future<void> addLocalBundle(
      String id,
      String hash,
      int sequence,
      DateTime createdAt,
    ) => db
        .into(db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: id,
            merchantId: merchant,
            branchId: const Value(branch),
            entityType: postingBundleEntityType,
            entityId: 'tx-$id',
            operation: 'insert',
            payload: jsonEncode({
              'event_id': id,
              'payload_hash': hash,
              'device_id': deviceId,
              'writer_epoch': 2,
              'device_sequence': sequence,
            }),
            createdAt: createdAt,
          ),
        );

    Future<void> lockAfterRestore() async {
      final snapshot = await serializer.serialize(
        merchantId: merchant,
        branchId: branch,
      );
      await deserializer.restore(snapshot, requireCloudReconciliation: true);
      expect(
        await BackupRepositoryImpl(
          serializer,
          deserializer,
          db: db,
        ).isRestoreReconciliationPending(),
        isTrue,
      );
    }

    SyncRepositoryImpl syncRepoFor(
      CloudSyncClient client,
      _SeededCloudDevice ctx,
    ) => SyncRepositoryImpl(
      db,
      client,
      ctx.connectivity,
      licenceStore: ctx.licenceStore,
      licenceVerifier: licenceKey.verifier,
    );

    Future<String?> postingCursor() async {
      final row =
          await (db.select(db.syncPullCursors)..where(
                (tbl) =>
                    tbl.merchantId.equals(merchant) &
                    tbl.scopeKey.equals(
                      '${SyncScope.posting.wireValue}:$branch',
                    ),
              ))
              .getSingleOrNull();
      return row?.cursorToken;
    }

    Future<Map<String, dynamic>?> recordedGap() async {
      final row =
          await (db.select(db.syncMeta)..where(
                (tbl) => tbl.key.equals(
                  SyncRepositoryImpl.metaRestoreReconciliationGap,
                ),
              ))
              .getSingleOrNull();
      return row == null
          ? null
          : Map<String, dynamic>.from(jsonDecode(row.value) as Map);
    }

    Future<void> expectWriteGateClosed(_SeededCloudDevice ctx) => expectLater(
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

    test('a server-only event keeps the restore read-only gate closed across retries', () async {
      final ctx = await seedCloudDevice();
      await addLocalBundle(
        'ev-acked',
        'hash-acked',
        3,
        DateTime.utc(2026, 1, 2),
      );
      await addLocalBundle(
        'ev-pending',
        'hash-pending',
        4,
        DateTime.utc(2026, 1, 3),
      );
      await lockAfterRestore();

      // This operation exists on the server only: the restored copy was
      // taken before it, so its sale, stock and cash effects are absent.
      final client = _ReconcileCloudClient(
        status: status(lastSequence: 5),
        watermark: watermark(
          serverLastSequence: 5,
          lastEvent: 'ev-server-only',
        ),
        postingUpdates: [bundle('ev-server-only', 'hash-server-only', 5)],
      );
      final syncRepo = syncRepoFor(client, ctx);

      // Retrying never changes the verdict and never repeats any effect.
      for (var attempt = 0; attempt < 3; attempt++) {
        final result = await syncRepo.syncAll(
          merchantId: merchant,
          branchId: branch,
        );
        expect(result.errorMessage, isNotNull);
        final locked = await ctx.backupRepo.isRestoreReconciliationPending();
        final rows = await db.select(db.sales).get();
        expect(locked || rows.any((row) => row.id == 'sale-17'), isTrue);
        expect(locked, isTrue);
        expect(rows, isEmpty);
      }
      await expectWriteGateClosed(ctx);

      // The pointer, counters and outbox all stay where the restore left
      // them, and nothing is delivered while completeness is unproven.
      expect(client.pushedLive, isEmpty);
      expect(client.pushedRecovery, isEmpty);
      expect(await postingCursor(), isNull);
      expect(await db.select(db.documentCounters).get(), isEmpty);
      expect(await db.select(db.postingDeviceSequences).get(), isEmpty);
      final pending = await (db.select(
        db.syncOutbox,
      )..where((row) => row.id.equals('ev-pending'))).getSingle();
      expect(pending.status, 'pending');
      expect(pending.retryCount, 0);
      final gap = await recordedGap();
      expect(gap!['missing_event_ids'], ['ev-server-only']);
      expect(gap['log_incomplete'], isFalse);
      expect(gap['watermark_uncovered'], isFalse);
    });

    test('matching the missing event locally unlocks once without repeating effects', () async {
      final ctx = await seedCloudDevice();
      await addLocalBundle(
        'ev-acked',
        'hash-acked',
        3,
        DateTime.utc(2026, 1, 2),
      );
      await addLocalBundle(
        'ev-pending',
        'hash-pending',
        4,
        DateTime.utc(2026, 1, 3),
      );
      await lockAfterRestore();
      final serverLog = [
        bundle('ev-acked', 'hash-acked', 5),
        bundle('ev-server-only', 'hash-server-only', 6),
      ];
      final client = _ReconcileCloudClient(
        status: status(lastSequence: 6),
        watermark: watermark(
          serverLastSequence: 6,
          lastEvent: 'ev-server-only',
        ),
        postingUpdates: serverLog,
      );
      final syncRepo = syncRepoFor(client, ctx);

      final locked = await syncRepo.syncAll(
        merchantId: merchant,
        branchId: branch,
      );
      expect(locked.errorMessage, isNotNull);
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);

      // A newer backup carries the operation with its original identity.
      await db
          .into(db.postingReceipts)
          .insert(
            PostingReceiptsCompanion.insert(
              merchantId: merchant,
              transactionId: 'tx-ev-server-only',
              branchId: branch,
              deviceId: deviceId,
              writerEpoch: 2,
              actorId: userId,
              action: 'sale.checkout',
              payloadHash: 'request-server-only',
              eventId: 'ev-server-only',
            ),
          );

      for (var attempt = 0; attempt < 2; attempt++) {
        final result = await syncRepo.syncAll(
          merchantId: merchant,
          branchId: branch,
        );
        expect(result.errorMessage, isNull);
      }
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isFalse);
      expect(await recordedGap(), isNull);
      expect(client.pushedLive.map((e) => e.id).toList(), ['ev-pending']);
      expect(await postingCursor(), isNotNull);
      final counter =
          await (db.select(db.documentCounters)..where(
                (row) =>
                    row.branchId.equals(branch) &
                    row.documentType.equals('sale') &
                    row.writerEpoch.equals(2),
              ))
              .getSingle();
      expect(counter.lastNumber, 17);
      final sequence = await (db.select(
        db.postingDeviceSequences,
      )..where((row) => row.deviceId.equals(deviceId))).getSingle();
      expect(sequence.lastSequence, 6);
      final postingCtx = await ctx.authorizer.authorizeCheckout(
        merchantId: merchant,
        branchId: branch,
        sessionId: ctx.session.id,
      );
      expect(postingCtx.writerEpoch, 2);
    });

    test('a branch log split across pages is matched on every page before unlocking', () async {
      final ctx = await seedCloudDevice();
      await addLocalBundle('ev-1', 'hash-1', 1, DateTime.utc(2026, 1, 2));
      await addLocalBundle('ev-2', 'hash-2', 2, DateTime.utc(2026, 1, 3));
      await addLocalBundle('ev-3', 'hash-3', 3, DateTime.utc(2026, 1, 4));
      await lockAfterRestore();

      final missingOnLastPage = _PagedLogClient(
        status: status(lastSequence: 3),
        watermark: watermark(serverLastSequence: 3),
        pages: [
          [bundle('ev-1', 'hash-1', 1), bundle('ev-2', 'hash-2', 2)],
          [bundle('ev-unknown', 'hash-unknown', 3)],
        ],
      );
      final locked = await syncRepoFor(
        missingOnLastPage,
        ctx,
      ).syncAll(merchantId: merchant, branchId: branch);
      expect(locked.errorMessage, isNotNull);
      // Page 0, page 1, then the server echoes the cursor: the log is exhausted.
      expect(missingOnLastPage.requestedCursors, [null, 'p0', 'p1']);
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
      expect(await postingCursor(), isNull);
      expect(missingOnLastPage.pushedLive, isEmpty);
      expect((await recordedGap())!['missing_event_ids'], ['ev-unknown']);

      final complete = _PagedLogClient(
        status: status(lastSequence: 3),
        watermark: watermark(serverLastSequence: 3),
        pages: [
          [bundle('ev-1', 'hash-1', 1), bundle('ev-2', 'hash-2', 2)],
          [bundle('ev-3', 'hash-3', 3)],
        ],
      );
      final result = await syncRepoFor(
        complete,
        ctx,
      ).syncAll(merchantId: merchant, branchId: branch);
      expect(result.errorMessage, isNull);
      // Three reconciliation pages, then the routine posting pull after unlocking.
      expect(complete.requestedCursors, [null, 'p0', 'p1', 'p1']);
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isFalse);
      expect(await postingCursor(), 'p1');
      expect(complete.pushedLive, isEmpty);
    });

    test(
      'a disconnect in the middle of the pull keeps the gate and retries',
      () async {
        final ctx = await seedCloudDevice();
        await addLocalBundle('ev-1', 'hash-1', 1, DateTime.utc(2026, 1, 2));
        await addLocalBundle('ev-2', 'hash-2', 2, DateTime.utc(2026, 1, 3));
        await lockAfterRestore();

        final dropped = _PagedLogClient(
          status: status(lastSequence: 2),
          watermark: watermark(serverLastSequence: 2),
          pages: [
            [bundle('ev-1', 'hash-1', 1)],
            [bundle('ev-2', 'hash-2', 2)],
          ],
          failOnCursor: 'p0',
        );
        final result = await syncRepoFor(
          dropped,
          ctx,
        ).syncAll(merchantId: merchant, branchId: branch);
        expect(result.errorMessage, isNotNull);
        expect(dropped.requestedCursors, [null, 'p0']);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
        expect(await postingCursor(), isNull);
        expect(dropped.pushedLive, isEmpty);
        expect(await recordedGap(), isNull);
        // The first page was verified but nothing was committed for it.
        expect(
          (await (db.select(
            db.syncOutbox,
          )..where((row) => row.id.equals('ev-1'))).getSingle()).status,
          'pending',
        );
        await expectWriteGateClosed(ctx);

        final reconnected = _PagedLogClient(
          status: status(lastSequence: 2),
          watermark: watermark(serverLastSequence: 2),
          pages: [
            [bundle('ev-1', 'hash-1', 1)],
            [bundle('ev-2', 'hash-2', 2)],
          ],
        );
        final recovered = await syncRepoFor(
          reconnected,
          ctx,
        ).syncAll(merchantId: merchant, branchId: branch);
        expect(recovered.errorMessage, isNull);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isFalse);
        expect(await postingCursor(), 'p1');
        expect(
          (await db.select(db.syncOutbox).get()).map((row) => row.status),
          everyElement('synced'),
        );
      },
    );

    test('restored history can span more than 50 unique pages', () async {
      final ctx = await seedCloudDevice();
      for (var i = 1; i <= 55; i++) {
        await addLocalBundle('ev-$i', 'hash-$i', i, DateTime.utc(2026, 1, 2));
      }
      await lockAfterRestore();
      final client = _PagedLogClient(
        status: status(lastSequence: 55),
        watermark: watermark(serverLastSequence: 55),
        pages: [
          for (var i = 1; i <= 55; i++) [bundle('ev-$i', 'hash-$i', i)],
        ],
      );
      final result = await syncRepoFor(
        client,
        ctx,
      ).syncAll(merchantId: merchant, branchId: branch);
      expect(result.errorMessage, isNull);
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isFalse);
    });

    test('a repeated event on a new page keeps the gate closed', () async {
      final ctx = await seedCloudDevice();
      await addLocalBundle(
        'ev-endless-0',
        'hash-ev-endless-0',
        1,
        DateTime.utc(2026, 1, 2),
      );
      await lockAfterRestore();

      final client = _PagedLogClient(
        status: status(lastSequence: 1),
        watermark: watermark(serverLastSequence: 1),
        endless: true,
      );
      final result = await syncRepoFor(
        client,
        ctx,
      ).syncAll(merchantId: merchant, branchId: branch);
      expect(result.errorMessage, isNotNull);
      expect(client.requestedCursors, hasLength(2));
      expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
      expect(await postingCursor(), isNull);
      final gap = (await recordedGap())!;
      expect(gap['log_incomplete'], isTrue);
      expect(gap['missing_event_ids'], isEmpty);
    });

    test(
      'a fetched log that stops before the server watermark keeps the gate',
      () async {
        final ctx = await seedCloudDevice();
        await addLocalBundle('ev-1', 'hash-1', 1, DateTime.utc(2026, 1, 2));
        await lockAfterRestore();

        final client = _PagedLogClient(
          status: status(lastSequence: 2),
          watermark: BranchWatermark(
            merchantId: merchant,
            branchId: branch,
            deviceId: deviceId,
            deviceStatus: 'active',
            writerId: writerId,
            writerEpoch: 2,
            writerEpochStatus: 'active',
            serverLastSequence: 2,
            branchLastSequence: 2,
            branchLastEventId: 'ev-never-delivered',
            policyVersion: 1,
            serverTime: DateTime.now().toUtc(),
          ),
          pages: [
            [bundle('ev-1', 'hash-1', 1)],
          ],
        );
        final result = await syncRepoFor(
          client,
          ctx,
        ).syncAll(merchantId: merchant, branchId: branch);
        expect(result.errorMessage, isNotNull);
        expect(await ctx.backupRepo.isRestoreReconciliationPending(), isTrue);
        expect(await postingCursor(), isNull);
        final gap = (await recordedGap())!;
        expect(gap['watermark_uncovered'], isTrue);
        expect(gap['missing_event_ids'], isEmpty);
        expect(gap['log_incomplete'], isFalse);
      },
    );
  });
}
