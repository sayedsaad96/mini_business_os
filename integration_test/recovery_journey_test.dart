import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';

// Local-only fake authority: this journey does not qualify staff permissions.
class LocalAuthority implements PostingAuthority {
  @override
  String captureSession() => 'local-session';
  @override
  Future<PostingContext> resolve(
    PostingRequest request,
    String sessionId,
  ) async => const PostingContext(
    merchantId: 'local-merchant',
    branchId: 'local-branch',
    deviceId: 'local-device',
    writerEpoch: 1,
    actorId: 'local-user',
    sessionId: 'local-session',
  );
  @override
  Future<void> authorize(
    PostingRequest request,
    PostingContext context,
  ) async {}
  @override
  void verifyCurrentSession(PostingContext context) {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'local encrypted backup rejects stale restore after offline post and reopen',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'mbos-recovery-journey-',
      );
      final file = File('${directory.path}/local.sqlite');
      var db = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: 'local-merchant',
              merchantCode: 'LOCAL',
              businessName: 'Synthetic shop',
              businessPreset: 'general',
            ),
          );
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'local-branch',
              merchantId: 'local-merchant',
              branchCode: 'LOCAL',
              name: 'Synthetic branch',
            ),
          );
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'local-device',
              merchantId: 'local-merchant',
              branchId: const Value('local-branch'),
              deviceName: 'Local test',
              platform: 'test',
            ),
          );
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: 'local-user',
              merchantId: 'local-merchant',
              branchId: const Value('local-branch'),
              name: 'Local test user',
              role: 'owner',
              // Synthetic legacy-shaped verifier; no PIN authentication is tested.
              pinHash: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            ),
          );
      var backup = BackupRepositoryImpl(
        BackupSerializer(db),
        BackupDeserializer.forTesting(db),
      );
      var gateway = PostingGateway(db, LocalAuthority());
      Future<void> post(String id) async {
        await gateway.post(
          PostingRequest(
            transactionId: id,
            action: 'sale',
            payloadHash: 'hash-$id',
          ),
          (context) async {
            await context.allocateDocumentNumber(
              documentType: 'sale',
              documentId: id,
            );
            return PostingCommit(effects: {'invoice': id});
          },
        );
      }

      await post('offline-1');
      final package = await backup.createBackupPackage(
        merchantId: 'local-merchant',
        branchId: 'local-branch',
      );
      final path = await backup.saveBackupToFile(
        package,
        passphrase: 'local recovery phrase',
        customDirectory: directory.path,
      );
      final content = await File(path).readAsString();
      expect(content, isNot(contains('Synthetic shop')));
      await post('offline-2');
      await db.close();
      db = AppDatabase.forTesting(NativeDatabase(file));
      backup = BackupRepositoryImpl(
        BackupSerializer(db),
        BackupDeserializer.forTesting(db),
      );
      gateway = PostingGateway(db, LocalAuthority());
      final wrongPhrase = await backup.inspectBackupPayload(
        content,
        currentMerchantId: 'local-merchant',
        currentBranchId: 'local-branch',
        passphrase: 'wrong',
      );
      expect(wrongPhrase.canRestore, isFalse);
      final inspected = await backup.inspectBackupPayload(
        content,
        currentMerchantId: 'local-merchant',
        currentBranchId: 'local-branch',
        passphrase: 'local recovery phrase',
      );
      expect(inspected.canRestore, isTrue);
      await expectLater(
        backup.restoreFromPackage(inspected.package!),
        throwsStateError,
      );
      final receipts = await db.select(db.postingReceipts).get();
      final outbox = await db.select(db.syncOutbox).get();
      expect(
        receipts.map((receipt) => receipt.transactionId),
        unorderedEquals(['offline-1', 'offline-2']),
      );
      expect(
        receipts.map((receipt) => receipt.eventId),
        unorderedEquals(outbox.map((event) => event.id)),
      );
      expect(
        receipts.every(
          (receipt) =>
              receipt.merchantId == 'local-merchant' &&
              receipt.branchId == 'local-branch' &&
              receipt.deviceId == 'local-device' &&
              receipt.actorId == 'local-user' &&
              receipt.writerEpoch == 1,
        ),
        isTrue,
      );
      expect((await db.select(db.documentCounters).getSingle()).lastNumber, 2);
      // A fresh snapshot includes the committed offline history and can be
      // inspected and restored in the same local scope without discarding it.
      final currentPackage = await backup.createBackupPackage(
        merchantId: 'local-merchant',
        branchId: 'local-branch',
      );
      final currentPath = await backup.saveBackupToFile(
        currentPackage,
        passphrase: 'local recovery phrase',
        customDirectory: directory.path,
      );
      final current = await backup.inspectBackupPayload(
        await File(currentPath).readAsString(),
        currentMerchantId: 'local-merchant',
        currentBranchId: 'local-branch',
        passphrase: 'local recovery phrase',
      );
      expect(current.canRestore, isTrue);
      await backup.restoreFromPackage(current.package!);
      final restored = await db.select(db.postingReceipts).get();
      expect(
        restored.map((receipt) => receipt.eventId),
        unorderedEquals(receipts.map((receipt) => receipt.eventId)),
      );
      expect(
        (await db.select(db.syncOutbox).get()).map((event) => event.id),
        unorderedEquals(outbox.map((event) => event.id)),
      );
      expect((await db.select(db.documentCounters).getSingle()).lastNumber, 2);
      await post(
        'offline-2',
      ); // retry after restart must not issue another number
      expect(await db.select(db.postingReceipts).get(), hasLength(2));
      expect((await db.select(db.documentCounters).getSingle()).lastNumber, 2);
    },
  );
}
