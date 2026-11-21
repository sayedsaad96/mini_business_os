import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/sale_price_revision.dart';
import '../../domain/models/backup_package.dart';

List<InvoiceRevisionEntry> readBackupInvoiceRevisions(BackupPackage package) {
  if (package.manifest.schemaVersion < 14) return const [];
  final data = package.data;
  final revisions = data['invoiceRevisions'];
  if (revisions == null) {
    throw StateError('Invoice revision data is incomplete.');
  }
  final hasPriceCredits = package.manifest.schemaVersion >= 18;
  final credits = {
    if (hasPriceCredits)
      for (final entry in data['partyTransactions'] ?? const [])
        if (entry['id'] case final String id
            when id.startsWith('invoice-revision/'))
          id: entry,
  };
  if (revisions.isEmpty && credits.isEmpty) return const [];

  final sources = {
    for (final row in data['sales'] ?? const []) ('sale', row['id']): row,
    for (final row in data['purchases'] ?? const [])
      ('purchase', row['id']): row,
  };
  final branches = {
    for (final row in data['branches'] ?? const [])
      row['id']: row['merchantId'],
  };
  final rows =
      revisions
          .map(
            (row) => InvoiceRevisionEntry.fromJson(
              hasPriceCredits
                  ? row
                  : {...row, 'creditAmount': null, 'taxCreditAmount': null},
            ),
          )
          .toList()
        ..sort((a, b) => a.revisionNumber.compareTo(b.revisionNumber));
  final heads = <(String, String), (InvoiceRevisionEntry, String?)>{};
  final priceHeads = <String, InvoiceRevisionSnapshot>{};
  final originalLines = <Object?, List<Map<String, Object?>>>{};
  for (final line in data['saleItems'] ?? const []) {
    (originalLines[line['saleId']] ??= []).add(line);
  }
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
        row.id.trim().isEmpty ||
        row.actorId.trim().isEmpty ||
        row.deviceId.trim().isEmpty ||
        row.reason.trim().isEmpty ||
        row.businessTransactionId != 'invoice-revision/${row.id}') {
      throw StateError('Invalid invoice revision history.');
    }
    if (row.creditAmount == null && row.taxCreditAmount == null) {
      if (before.notes == after.notes ||
          before.encode(notes: after.notes) !=
              after.encode(notes: after.notes)) {
        throw StateError('Invalid invoice note revision.');
      }
    } else {
      if (row.invoiceKind != 'sale') {
        throw StateError('Invalid sale price revision.');
      }
      final previousPrice = priceHeads[row.invoiceId];
      _validatePriceCredit(
        row,
        before,
        after,
        source,
        previousPrice,
        originalLines[row.invoiceId] ?? const [],
        credits.remove(row.businessTransactionId),
      );
      priceHeads[row.invoiceId] = after;
    }
    heads[key] = (row, after.notes);
  }
  if (credits.isNotEmpty) {
    throw StateError('A sale price credit has no invoice revision.');
  }
  return rows;
}

void _validatePriceCredit(
  InvoiceRevisionEntry row,
  InvoiceRevisionSnapshot before,
  InvoiceRevisionSnapshot after,
  Map<String, dynamic> source,
  InvoiceRevisionSnapshot? previous,
  List<Map<String, Object?>> originalLines,
  Map<String, dynamic>? ledger,
) {
  final expectedHeader = previous?.invoice ?? source;
  final expectedLines = {
    for (final line in previous?.lines ?? originalLines) line['id']: line,
  };
  if (before.notes != after.notes ||
      [
        'subtotal',
        'discountAmount',
        'taxAmount',
        'totalAmount',
      ].any((field) => before.invoice[field] != expectedHeader[field]) ||
      before.lines.length != expectedLines.length ||
      before.lines.any((line) => !_sameLine(line, expectedLines[line['id']])) ||
      ledger == null ||
      ledger['merchantId'] != row.merchantId ||
      ledger['branchId'] != row.branchId ||
      ledger['partyType'] != 'customer' ||
      ledger['partyId'] != source['customerId'] ||
      ledger['transactionType'] != 'adjustment' ||
      ledger['direction'] != 'credit' ||
      ledger['referenceId'] != row.id ||
      ledger['amount'] != row.creditAmount ||
      ledger['createdAt'] != row.toJson()['createdAt'] ||
      ledger['moneyAccountId'] != null) {
    throw StateError(
      'Sale price revision does not match its source or ledger credit.',
    );
  }
  final prices = {
    for (final line in before.lines) line['id']: line['unitPrice'],
  };
  final changed = after.lines
      .where((line) => line['unitPrice'] != prices[line['id']])
      .singleOrNull;
  if (changed == null ||
      changed['id'] is! String ||
      changed['unitPrice'] is! int) {
    throw StateError('Sale price revision must lower a single posted line.');
  }
  final expected = lowerSaleLinePrice(
    before,
    changed['id'] as String,
    changed['unitPrice'] as int,
  );
  if (expected.credit != row.creditAmount ||
      expected.taxCredit != row.taxCreditAmount ||
      expected.after.encode(notes: before.notes) !=
          after.encode(notes: after.notes)) {
    throw StateError('Sale price revision amounts do not reconcile.');
  }
}

bool _sameLine(Map<String, Object?> a, Map<String, Object?>? b) =>
    b != null &&
    a.length == b.length &&
    a.entries.every(
      (entry) => b.containsKey(entry.key) && b[entry.key] == entry.value,
    );
