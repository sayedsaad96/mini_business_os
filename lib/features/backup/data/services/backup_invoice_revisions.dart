import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../domain/models/backup_package.dart';

List<InvoiceRevisionEntry> readBackupInvoiceRevisions(BackupPackage package) {
  if (package.manifest.schemaVersion < 14) return const [];
  final data = package.data;
  final revisions = data['invoiceRevisions'];
  if (revisions == null) {
    throw StateError('Invoice revision data is incomplete.');
  }
  if (revisions.isEmpty) return const [];

  final sources = {
    for (final row in data['sales'] ?? const []) ('sale', row['id']): row,
    for (final row in data['purchases'] ?? const [])
      ('purchase', row['id']): row,
  };
  final branches = {
    for (final row in data['branches'] ?? const [])
      row['id']: row['merchantId'],
  };
  final rows = revisions.map(InvoiceRevisionEntry.fromJson).toList()
    ..sort((a, b) => a.revisionNumber.compareTo(b.revisionNumber));
  final heads = <(String, String), (InvoiceRevisionEntry, String?)>{};
  for (final row in rows) {
    final key = (row.invoiceKind, row.invoiceId);
    final source = sources[key];
    final prior = heads[key];
    final before = InvoiceRevisionSnapshot.decode(row.beforeSnapshot);
    final after = InvoiceRevisionSnapshot.decode(row.afterSnapshot);
    final expectedNote = prior == null ? (source?['notes']) : prior.$2;
    if (row.merchantId != package.manifest.merchantId ||
        branches[row.branchId] != row.merchantId ||
        source == null ||
        source['merchantId'] != row.merchantId ||
        source['branchId'] != row.branchId ||
        source['status'] == 'cancelled' ||
        before.invoice['id'] != row.invoiceId ||
        before.invoice['merchantId'] != row.merchantId ||
        before.invoice['branchId'] != row.branchId ||
        row.revisionNumber != (prior?.$1.revisionNumber ?? 0) + 1 ||
        row.previousRevisionId != prior?.$1.id ||
        before.notes != expectedNote ||
        before.notes == after.notes ||
        before.encode(notes: after.notes) != after.encode(notes: after.notes) ||
        row.id.trim().isEmpty ||
        row.actorId.trim().isEmpty ||
        row.deviceId.trim().isEmpty ||
        row.reason.trim().isEmpty ||
        row.businessTransactionId != 'invoice-revision/${row.id}') {
      throw StateError('Invalid invoice revision history.');
    }
    heads[key] = (row, after.notes);
  }
  return rows;
}
