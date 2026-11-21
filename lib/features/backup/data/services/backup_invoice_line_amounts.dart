import '../../../../core/money/invoice_tax.dart';
import '../../domain/models/backup_package.dart';

const _taxFields = [
  'taxMode',
  'taxRateBasisPoints',
  'unitNetPrice',
  'unitGrossPrice',
  'lineNetAmount',
];

void validateBackupInvoiceLineAmounts(BackupPackage package) {
  if (package.manifest.schemaVersion < 15) return;
  for (final (invoiceTable, lineTable, link, lineTotal, unitPrice) in [
    ('sales', 'saleItems', 'saleId', 'totalPrice', 'unitPrice'),
    ('purchases', 'purchaseItems', 'purchaseId', 'totalCost', 'unitCost'),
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
      if (package.manifest.schemaVersion >= 17 &&
          !_taxFields.every(line.containsKey)) {
        throw StateError('Invoice tax evidence is missing from backup');
      }
      (invoiceLines[invoiceId] ??= []).add(line);
    }

    for (final entry in invoiceLines.entries) {
      final invoice = invoices[entry.key]!;
      if (package.manifest.schemaVersion >= 17 &&
          entry.value.any(
            (line) => _taxFields.any((field) => line[field] != null),
          )) {
        _validateExplicitTaxes(invoice, entry.value, lineTotal, unitPrice);
        continue;
      }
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
) => schemaVersion >= 17
    ? line
    : {
        ...line,
        for (final field in _taxFields) field: null,
        if (schemaVersion < 15) ...{
          'invoiceDiscountShare': null,
          'lineTaxAmount': null,
        },
      };

void _validateExplicitTaxes(
  Map<String, dynamic> invoice,
  List<Map<String, dynamic>> lines,
  String subtotalKey,
  String unitPriceKey,
) {
  var net = BigInt.zero;
  var tax = BigInt.zero;
  var discount = BigInt.zero;
  for (final line in lines) {
    final mode = line['taxMode'];
    final rate = line['taxRateBasisPoints'];
    final share = line['invoiceDiscountShare'];
    final price = line[unitPriceKey];
    final subtotal = line[subtotalKey];
    if (mode is! String ||
        rate is! int ||
        share is! int ||
        price is! int ||
        subtotal is! int) {
      throw StateError('Invalid invoice tax evidence in backup');
    }
    final InvoiceLineTax calculated;
    try {
      calculated = InvoiceTaxLine(
        unitPrice: price,
        quotedSubtotal: subtotal,
        rule: InvoiceTaxRule.fromStorage(mode, rate),
      ).calculate(share);
    } on ArgumentError {
      throw StateError('Invalid invoice tax rule in backup');
    }
    if (line['unitNetPrice'] != calculated.unitNetPrice ||
        line['unitGrossPrice'] != calculated.unitGrossPrice ||
        line['lineNetAmount'] != calculated.netAmount ||
        line['lineTaxAmount'] != calculated.taxAmount) {
      throw StateError('Invoice tax evidence does not match the posted line');
    }
    net += BigInt.from(calculated.netAmount);
    tax += BigInt.from(calculated.taxAmount);
    discount += BigInt.from(share);
  }
  if (!_matchesMinor(invoice['subtotal'], net + discount) ||
      !_matchesMinor(invoice['discountAmount'], discount) ||
      !_matchesMinor(invoice['taxAmount'], tax) ||
      !_matchesMinor(invoice['totalAmount'], net + tax)) {
    throw StateError('Explicit invoice tax does not reconcile in backup');
  }
}

bool _matchesMinor(Object? amount, BigInt expected) =>
    amount is int && BigInt.from(amount) == expected;

bool _matchesTotal(Iterable<int?> amounts, int total) =>
    amounts.every((amount) => amount != null) &&
    amounts.fold(BigInt.zero, (sum, amount) => sum + BigInt.from(amount!)) ==
        BigInt.from(total);
