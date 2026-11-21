import 'package:drift/drift.dart';

import '../money/invoice_tax.dart';
import 'app_database.dart';
import 'invoice_revision_snapshot.dart';
import 'money_account_ledger.dart';

Future<int> salePriceCreditsInRange(
  AppDatabase db, {
  required String merchantId,
  String? branchId,
  required DateTime start,
  required DateTime end,
}) async {
  final revisions = db.invoiceRevisions;
  final sum = revisions.creditAmount.sum();
  final row =
      await (db.selectOnly(revisions)
            ..addColumns([sum])
            ..where(
              revisions.merchantId.equals(merchantId) &
                  revisions.invoiceKind.equals('sale') &
                  revisions.createdAt.isBetweenValues(start, end) &
                  (branchId == null
                      ? const Constant(true)
                      : revisions.branchId.equals(branchId)),
            ))
          .getSingle();
  return row.read(sum) ?? 0;
}

Future<({SaleEntry sale, List<SaleItemEntry> items})> loadEffectiveSalePrices(
  AppDatabase db,
  SaleEntry source,
) async {
  final items = await (db.select(
    db.saleItems,
  )..where((item) => item.saleId.equals(source.id))).get();
  final revision =
      await (db.select(db.invoiceRevisions)
            ..where(
              (row) =>
                  row.invoiceKind.equals('sale') &
                  row.invoiceId.equals(source.id) &
                  row.merchantId.equals(source.merchantId) &
                  row.branchId.equals(source.branchId) &
                  row.creditAmount.isNotNull(),
            )
            ..orderBy([(row) => OrderingTerm.desc(row.revisionNumber)])
            ..limit(1))
          .getSingleOrNull();
  if (revision == null) return (sale: source, items: items);
  final effective = InvoiceRevisionSnapshot.decode(revision.afterSnapshot);
  final byId = {for (final line in effective.lines) line['id']: line};
  return (
    sale: source.copyWith(
      subtotal: effective.invoice['subtotal'] as int,
      taxAmount: effective.invoice['taxAmount'] as int,
      totalAmount: effective.invoice['totalAmount'] as int,
    ),
    items: [for (final item in items) _effectiveLine(item, byId[item.id]!)],
  );
}

SaleItemEntry _effectiveLine(SaleItemEntry item, Map<String, Object?> line) =>
    item.copyWith(
      unitPrice: line['unitPrice'] as int,
      totalPrice: line['totalPrice'] as int,
      lineTaxAmount: Value(line['lineTaxAmount'] as int?),
      lineNetAmount: Value(line['lineNetAmount'] as int?),
      unitNetPrice: Value(line['unitNetPrice'] as int?),
      unitGrossPrice: Value(line['unitGrossPrice'] as int?),
    );

InvoiceRevisionSnapshot snapshotSale(
  SaleEntry sale,
  List<SaleItemEntry> items, {
  required String? notes,
}) => InvoiceRevisionSnapshot(
  invoice: sale.toJson(),
  notes: notes,
  lines: [
    for (final line in (List.of(items)..sort((a, b) => a.id.compareTo(b.id))))
      {
        ...line.toJson(),
        'issuedInventoryValue': line.issuedInventoryValue?.toString(),
      },
  ],
);

class SalePriceRevisionChange {
  const SalePriceRevisionChange(
    this.after,
    this.originalUnitPrice,
    this.netCredit,
    this.taxCredit,
  );

  final InvoiceRevisionSnapshot after;
  final int originalUnitPrice, netCredit, taxCredit;
  int get credit => netCredit + taxCredit;
}

SalePriceRevisionChange lowerSaleLinePrice(
  InvoiceRevisionSnapshot before,
  String itemId,
  int newPrice,
) {
  final index = before.lines.indexWhere((line) => line['id'] == itemId);
  if (index < 0) throw StateError('البند غير موجود في فاتورة البيع');
  final line = before.lines[index];
  final unitPrice = line['unitPrice'] as int;
  if (newPrice < 0 || newPrice >= unitPrice) {
    throw StateError('أدخل سعرًا أقل من السعر الحالي للبند');
  }
  final quantity = line['quantityValue'] as int;
  final scale = line['quantityScale'] as int;
  final lineDiscount = line['discountAmount'] as int;
  final invoiceTax = before.invoice['taxAmount'] as int;
  final invoiceDiscount = before.invoice['discountAmount'] as int;
  final previousQuote = line['totalPrice'] as int;
  final share = line['invoiceDiscountShare'] as int?;
  final previousTax = line['lineTaxAmount'] as int?;
  final taxMode = line['taxMode'] as String?;
  final rule = InvoiceTaxRule.fromStorage(
    taxMode,
    line['taxRateBasisPoints'] as int?,
  );
  if (quantity <= 0 ||
      scale <= 0 ||
      lineDiscount < 0 ||
      (share == null && invoiceDiscount != 0) ||
      (taxMode != null && rule == null) ||
      (rule == null && (previousTax ?? invoiceTax) != 0)) {
    throw StateError(
      'بيانات الخصم أو الضريبة الأصلية تحتاج مراجعة قبل التصحيح',
    );
  }
  final allocatedDiscount = share ?? 0;
  BigInt extended(int price) =>
      BigInt.from(price) * BigInt.from(quantity) ~/ BigInt.from(scale);
  if (extended(unitPrice) - BigInt.from(lineDiscount) !=
      BigInt.from(previousQuote)) {
    throw StateError('سعر البند الأصلي لا يطابق كميته وخصمه');
  }
  final revisedQuote = MoneyAccountLedger.checkedMinorUnits(
    extended(newPrice) - BigInt.from(lineDiscount),
  );
  if (revisedQuote < allocatedDiscount) {
    throw StateError('السعر الجديد لا يغطي الخصومات المسجّلة على البند');
  }
  final original = InvoiceTaxLine(
    unitPrice: unitPrice,
    quotedSubtotal: previousQuote,
    rule: rule,
  ).calculate(allocatedDiscount);
  if (rule != null &&
      (previousTax != original.taxAmount ||
          line['lineNetAmount'] != original.netAmount ||
          line['unitNetPrice'] != original.unitNetPrice ||
          line['unitGrossPrice'] != original.unitGrossPrice)) {
    throw StateError('ضريبة البند الأصلية لا تطابق لقطة الفاتورة');
  }
  final revised = InvoiceTaxLine(
    unitPrice: newPrice,
    quotedSubtotal: revisedQuote,
    rule: rule,
  ).calculate(allocatedDiscount);
  final netCredit = original.netAmount - revised.netAmount;
  final taxCredit = original.taxAmount - revised.taxAmount;
  final credit = MoneyAccountLedger.checkedMinorUnits(
    BigInt.from(netCredit) + BigInt.from(taxCredit),
  );
  final subtotal = (before.invoice['subtotal'] as int) - netCredit;
  final total = (before.invoice['totalAmount'] as int) - credit;
  if (netCredit < 0 ||
      taxCredit < 0 ||
      credit <= 0 ||
      subtotal < invoiceDiscount ||
      taxCredit > invoiceTax ||
      total < 0 ||
      BigInt.from(subtotal) -
              BigInt.from(invoiceDiscount) +
              BigInt.from(invoiceTax - taxCredit) !=
          BigInt.from(total)) {
    throw StateError('فرق السعر لا يطابق إجمالي الفاتورة الأصلي');
  }

  return SalePriceRevisionChange(
    InvoiceRevisionSnapshot(
      notes: before.notes,
      invoice: {
        ...before.invoice,
        'subtotal': subtotal,
        'taxAmount': invoiceTax - taxCredit,
        'totalAmount': total,
      },
      lines: [
        ...before.lines.take(index),
        {
          ...line,
          'unitPrice': newPrice,
          'totalPrice': revisedQuote,
          if (rule != null) ...{
            'lineNetAmount': revised.netAmount,
            'lineTaxAmount': revised.taxAmount,
            'unitNetPrice': revised.unitNetPrice,
            'unitGrossPrice': revised.unitGrossPrice,
          },
        },
        ...before.lines.skip(index + 1),
      ],
    ),
    unitPrice,
    netCredit,
    taxCredit,
  );
}
