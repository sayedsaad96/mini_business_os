// Opt-in only. The provisioning operator passes ephemeral device codes in
// MBOS_QA_SESSION. Never run against a customer's activation codes.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/config/licence_config.dart';
import 'package:mini_business_os/core/config/server_config.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/canonical_json.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/time/business_time_zone.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/data/services/http_activation_client.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/models/device_licence.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/sync/data/repositories/sync_repository_impl.dart';
import 'package:mini_business_os/features/sync/data/services/connectivity_service.dart';
import 'package:mini_business_os/features/sync/data/services/server_cloud_sync_client.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_event.dart';
import 'package:mini_business_os/features/sync/domain/models/sync_scope.dart';
import 'package:uuid/uuid.dart';

void main() {
  test('paired writers, licence, retry, restoration and owner pulse', () async {
    final qa = jsonDecode(
      Platform.environment['MBOS_QA_SESSION']!,
    ) as Map<String, dynamic>;
    final String merchant = qa['mid'];
    final String tag = qa['tag'];
    expect(RegExp(r'^QA-[0-9a-f]{32}$').hasMatch(tag), isTrue);
    expect(Uri.parse(serverBaseUrl).scheme, 'https');
    final verifier = DeviceLicenceVerifier(configuredLicencePublicKey()!);
    final activation = HttpActivationClient(baseUrl: serverBaseUrl);
    final clients = <String, ServerCloudSyncClient>{};
    for (final id in ['w1', 'w2', 'o']) {
      final request = ActivationRequest(
        code: qa[id],
        deviceName: 'QA $id',
        deviceFingerprint: '$tag-$id',
        platform: 'windows',
      );
      final reg = await activation.redeem(request);
      expect(reg.merchantId, merchant);
      expect(reg.businessName, tag);
      expect(reg.branchId, qa[id == 'w2' ? 'b2' : 'b1']);
      final licence = verifier.verify(reg.licenceToken!);
      expect(licence.deviceId, reg.deviceId);
      expect(licence.isWriter, id != 'o');
      expect((await activation.redeem(request)).deviceId, reg.deviceId);
      final store = InMemoryDeviceLicenceStore();
      await store.save(
        StoredDeviceCredentials(
          licenceToken: reg.licenceToken!,
          deviceToken: reg.deviceToken!,
          production: true,
        ),
      );
      final client = ServerCloudSyncClient(
        baseUrl: serverBaseUrl,
        authHeaders: () => {
          'Authorization': 'Bearer ${store.cached!.deviceToken}',
        },
      );
      clients[id] = client;
      expect(await client.checkConnection(), isTrue);
      final renewed = await client.refreshLicence();
      expect(verifier.verify(renewed!.licenceToken).deviceId, reg.deviceId);
      final status = (await client.fetchDeviceStatus())!;
      expect(status.deviceId, reg.deviceId);
      await client.fetchOperatorMessages();
      await client.fetchFeatureFlags();
      stdout.writeln(
        'PASS $id activation, idempotency, licence, status, operator controls',
      );
      if (id == 'o') continue;
      final b = reg.branchId;
      final amount = id == 'w1' ? 12500 : 7000;
      final eventId = const Uuid().v5(Namespace.url.value, '$tag/$id/event');
      final tx = const Uuid().v5(Namespace.url.value, '$tag/$id/sale');
      final sale = {
        'id': tx,
        'branch_id': b,
        'merchant_id': merchant,
        'total_amount': amount,
      };
      final payload = <String, dynamic>{
        'schema_version': 2,
        'event_id': eventId,
        'transaction_id': tx,
        'merchant_id': merchant,
        'branch_id': b,
        'device_id': reg.deviceId,
        'writer_epoch': licence.writerEpoch,
        'device_sequence': 1,
        'action': 'sale.checkout',
        'request_hash': contentHash(sale),
        'effects': {'sale': sale},
      };
      payload['payload_hash'] = bundleContentHash(payload);
      final event = SyncEvent(
        id: eventId,
        merchantId: merchant,
        branchId: b,
        entityType: postingBundleEntityType,
        entityId: tx,
        operation: 'insert',
        payload: payload,
        createdAt: DateTime.now(),
      );
      for (var i = 0; i < 2; i++) {
        final ack = await client.pushEvents([event]);
        expect(ack.failedEventErrors, isEmpty);
        expect(ack.successfulEventIds, [eventId]);
      }
      final mark = (await client.fetchBranchWatermark())!;
      expect(mark.serverLastSequence, 1);
      expect(mark.branchLastEventId, eventId);
      await expectLater(
        client.pullDeltaPage(
          merchantId: merchant,
          branchId: qa[id == 'w1' ? 'b2' : 'b1'],
          scope: SyncScope.posting,
        ),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'HTTP status',
            contains('403'),
          ),
        ),
      );
      final log = await client.pullDeltaPage(
        merchantId: merchant,
        branchId: b,
        scope: SyncScope.posting,
      );
      expect(log.updates.single.data['payload_hash'], payload['payload_hash']);
      expect(
        (await client.pullDeltaPage(
          merchantId: merchant,
          branchId: b,
          scope: SyncScope.posting,
          after: log.nextCursor,
        )).updates,
        isEmpty,
      );
      stdout.writeln('PASS $id posting, duplicate ACK, watermark and cursor');
      if (id == 'w1') {
        for (final hasJournal in [false, true]) {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          try {
            final serializer = BackupSerializer(db);
            final restore = BackupDeserializer.forTesting(db);
            final backups = BackupRepositoryImpl(serializer, restore, db: db);
            await db
                .into(db.merchants)
                .insert(
                  MerchantsCompanion.insert(
                    id: merchant,
                    merchantCode: reg.merchantCode,
                    businessName: tag,
                    businessPreset: 'general_trade',
                  ),
                );
            await db
                .into(db.branches)
                .insert(
                  BranchesCompanion.insert(
                    id: b,
                    merchantId: merchant,
                    branchCode: 'B1',
                    name: 'QA',
                  ),
                );
            await db
                .into(db.devices)
                .insert(
                  DevicesCompanion.insert(
                    id: reg.deviceId,
                    merchantId: merchant,
                    branchId: Value(b),
                    deviceName: 'QA',
                    platform: 'windows',
                  ),
                );
            await db
                .into(db.users)
                .insert(
                  UsersCompanion.insert(
                    id: const Uuid().v4(),
                    merchantId: merchant,
                    branchId: Value(b),
                    name: 'QA owner',
                    role: 'owner',
                    pinHash: contentHash(const Uuid().v4()),
                  ),
                );
            if (hasJournal) {
              await db
                  .into(db.customers)
                  .insert(
                    CustomersCompanion.insert(
                      id: 'qa-customer',
                      merchantId: merchant,
                      branchId: Value(b),
                      name: 'QA',
                    ),
                  );
              await db
                  .into(db.sales)
                  .insert(
                    SalesCompanion.insert(
                      id: tx,
                      merchantId: merchant,
                      branchId: b,
                      invoiceNumber: 'QA-1',
                      customerId: 'qa-customer',
                      subtotal: amount,
                      totalAmount: amount,
                      paidAmount: Value(amount),
                    ),
                  );
              await db
                  .into(db.syncOutbox)
                  .insert(
                    SyncOutboxCompanion.insert(
                      id: eventId,
                      merchantId: merchant,
                      branchId: Value(b),
                      entityType: postingBundleEntityType,
                      entityId: tx,
                      operation: 'insert',
                      payload: jsonEncode(payload),
                      createdAt: DateTime.now(),
                    ),
                  );
            }
            final snapshot = await serializer.serialize(
              merchantId: merchant,
              branchId: b,
            );
            final network = ConnectivityService(autoStart: false);
            addTearDown(network.dispose);
            final repo = SyncRepositoryImpl(
              db,
              client,
              network,
              licenceStore: store,
              licenceVerifier: verifier,
            );
            await restore.restore(snapshot, requireCloudReconciliation: true);
            if (!hasJournal) {
              expect(
                (await repo.syncAll(
                  merchantId: merchant,
                  branchId: b,
                )).errorMessage,
                isNotNull,
              );
              expect(await backups.isRestoreReconciliationPending(), isTrue);
              expect(
                (await db.select(db.syncMeta).get()).any(
                  (r) =>
                      r.key ==
                          SyncRepositoryImpl.metaRestoreReconciliationGap &&
                      r.value.contains(eventId),
                ),
                isTrue,
              );
              continue;
            }
            expect(
              (await repo.syncAll(
                merchantId: merchant,
                branchId: b,
              )).errorMessage,
              isNull,
            );
            expect(await backups.isRestoreReconciliationPending(), isFalse);
            expect(
              (await db.select(db.syncOutbox).getSingle()).status,
              'synced',
            );
            final restored = await db.select(db.sales).getSingle();
            expect(restored.id, tx);
            expect(restored.totalAmount, amount);
          } finally {
            await db.close();
          }
        }
        stdout.writeln(
          'PASS stale restore stayed locked, matching outbox restored and reconciled',
        );
      }
      final day = BusinessTimeZone.dateAt(mark.serverTime, 'Africa/Cairo');
      await client.publishBranchTotals({
        'merchant_id': merchant,
        'branch_id': b,
        'device_id': reg.deviceId,
        'writer_epoch': licence.writerEpoch,
        'sequence': 1,
        'business_date': day.toIso8601String().split('T').first,
        'totals': {
          'sales': '$amount',
          'count': '1',
          'cash': '$amount',
          'shifts': '1',
          'receivables': '0',
          'payables': '0',
          'collections': '0',
          'expenses': '0',
        },
      });
    }
    final pulse = (await clients['o']!.fetchOwnerPulse())!;
    expect(pulse.merchantId, merchant);
    expect(
      {for (final b in pulse.branches) b.branchId: b.totals?['sales']},
      {qa['b1']: 12500, qa['b2']: 7000},
    );
    stdout.writeln('PASS paired owner reads precise totals from two branches');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
