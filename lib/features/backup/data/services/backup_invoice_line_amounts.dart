import '../../domain/models/backup_package.dart';

void validateBackupInvoiceLineAmounts(BackupPackage package) {
  if (package.manifest.schemaVersion < 15) return;
  for (final (invoiceTable, lineTable, link, lineTotal) in [
    ('sales', 'saleItems', 'saleId', 'totalPrice'),
    ('purchases', 'purchaseItems', 'purchaseId', 'totalCost'),
  ]) {
    final invoices = {
      for (final row in package.data[invoiceTable] ?? const [])
        if (row['merchantId'] == package.manifest.merchantId) row['id']: row,
    };
    final lines = package.data[lineTable];
    if (lines == null) {
      throw StateError('Invoice lines are missing from backup');
    }
    final invoiceLines = <Object?, List<Map<String, dynamic>>>{};
    for (final line in lines) {
      final invoiceId = line[link];
      final total = line[lineTotal];
      final discount = line['invoiceDiscountShare'];
      final tax = line['lineTaxAmount'];
      if (!invoices.containsKey(invoiceId) ||
          !line.containsKey('invoiceDiscountShare') ||
          !line.containsKey('lineTaxAmount') ||
          (discount != null &&
              (total is! int ||
                  discount is! int ||
                  discount < 0 ||
                  discount > total)) ||
          (tax != null && (discount == null || tax is! int || tax < 0))) {
        throw StateError('Invalid invoice line amounts in backup');
      }
      (invoiceLines[invoiceId] ??= []).add(line);
    }

    for (final entry in invoiceLines.entries) {
      final invoice = invoices[entry.key]!;
      final shares = entry.value.map(
        (line) => line['invoiceDiscountShare'] as int?,
      );
      final taxes = entry.value.map((line) => line['lineTaxAmount'] as int?);
      if (shares.every((share) => share == null)) continue;
      final headerDiscount = invoice['discountAmount'];
      final headerTax = invoice['taxAmount'];
      if (headerDiscount is! int || headerTax is! int) {
        throw StateError('Invalid invoice totals in backup');
      }
      final taxUnallocated =
          headerTax > 0 &&
          entry.value.length > 1 &&
          taxes.every((tax) => tax == null);
      if (!_matchesTotal(shares, headerDiscount) ||
          (!taxUnallocated && !_matchesTotal(taxes, headerTax))) {
        throw StateError('Invoice line amounts do not reconcile in backup');
      }
    }
  }
}

Map<String, dynamic> backupInvoiceLine(
  Map<String, dynamic> line,
  int schemaVersion,
) => schemaVersion >= 15
    ? line
    : {...line, 'invoiceDiscountShare': null, 'lineTaxAmount': null};

bool _matchesTotal(Iterable<int?> amounts, int total) =>
    amounts.every((amount) => amount != null) &&
    amounts.fold(BigInt.zero, (sum, amount) => sum + BigInt.from(amount!)) ==
        BigInt.from(total);
