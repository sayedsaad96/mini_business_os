import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_package_validation.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';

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
}
