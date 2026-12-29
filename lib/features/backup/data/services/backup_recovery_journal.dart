import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/backup_package.dart';

Future<Map<String, List<Map<String, dynamic>>>> readBackupRecoveryJournal(
  AppDatabase db,
  String merchantId,
) async {
  Future<List<Map<String, dynamic>>> rows<T extends Table, D extends DataClass>(
    TableInfo<T, D> table,
    TextColumn merchant,
  ) async {
    final entries =
        await (db.select(table)
              ..where((_) => merchant.equals(merchantId))
              ..orderBy([(_) => OrderingTerm.asc(table.rowId)]))
            .get();
    return [for (final entry in entries) entry.toJson()];
  }

  return {
    'syncOutbox': await rows(db.syncOutbox, db.syncOutbox.merchantId),
    'documentCounters': await rows(
      db.documentCounters,
      db.documentCounters.merchantId,
    ),
    'issuedDocumentNumbers': await rows(
      db.issuedDocumentNumbers,
      db.issuedDocumentNumbers.merchantId,
    ),
    'postingReceipts': await rows(
      db.postingReceipts,
      db.postingReceipts.merchantId,
    ),
    'postingDeviceSequences': await rows(
      db.postingDeviceSequences,
      db.postingDeviceSequences.merchantId,
    ),
  };
}

Future<void> requireMatchingBackupJournal(
  AppDatabase db,
  BackupPackage package,
) async {
  final current = await readBackupRecoveryJournal(
    db,
    package.manifest.merchantId,
  );
  for (final entry in current.entries) {
    final saved = package.data[entry.key] ?? const [];
    if (jsonEncode(saved) != jsonEncode(entry.value)) {
      throw StateError(
        l10n(
          'تحتاج النسخة إلى مصالحة سجل الترحيل والمزامنة قبل الاستعادة.',
          'The backup requires posting and sync journal reconciliation before restoring.',
        ),
      );
    }
  }
}
