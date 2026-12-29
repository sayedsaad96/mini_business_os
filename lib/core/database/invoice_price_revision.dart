import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';

import '../money/invoice_tax.dart';
import 'app_database.dart';
import 'invoice_revision_snapshot.dart';
import 'money_account_ledger.dart';

const purchasePriceRevaluationMovement = 'purchase_price_revaluation';
const invoicePriceRefundPrefix = 'invoice-revision-refund/';
const invoicePriceRefundAllocationPrefix = 'invoice-refund-allocation/';

String invoicePriceRefundId(String revisionId, String accountType) =>
    '$invoicePriceRefundPrefix$revisionId/$accountType';

String invoicePriceRefundAllocationId(String revisionId, String allocationId) =>
    '$invoicePriceRefundAllocationPrefix${Uri.encodeComponent(revisionId)}/$allocationId';

String? invoicePriceRefundRevisionForAllocation(String id) {
  if (!id.startsWith(invoicePriceRefundAllocationPrefix)) return null;
  final suffix = id.substring(invoicePriceRefundAllocationPrefix.length);
  final separator = suffix.indexOf('/');
  if (separator <= 0 || separator == suffix.length - 1) {
    throw const FormatException('Invalid refund allocation id');
  }
  return Uri.decodeComponent(suffix.substring(0, separator));
}

Future<int> salePriceCreditsInRange(
  AppDatabase db, {
  required String merchantId,
  String? branchId,
  required DateTime start,
  required DateTime end,
}) async => (await invoicePriceAdjustmentsInRange(
  db,
  merchantId: merchantId,
  branchId: branchId,
  invoiceKind: 'sale',
  start: start,
  end: end,
)).credits;

Future<({int credits, int taxCredits, int refunds})> invoicePriceAdjustmentsInRange(
  AppDatabase db, {
  required String merchantId,
  String? branchId,
  required String invoiceKind,
  required DateTime start,
  required DateTime end,
}) async {
  final revisions = db.invoiceRevisions;
  final credits = revisions.creditAmount.sum();
  final taxCredits = revisions.taxCreditAmount.sum();
  final refunds = revisions.refundAmount.sum();
  final row =
      await (db.selectOnly(revisions)
            ..addColumns([credits, taxCredits, refunds])
            ..where(
              revisions.merchantId.equals(merchantId) &
                  revisions.invoiceKind.equals(invoiceKind) &
                  revisions.createdAt.isBiggerOrEqualValue(start.toUtc()) &
                  revisions.createdAt.isSmallerThanValue(end.toUtc()) &
                  (branchId == null
                      ? const Constant(true)
                      : revisions.branchId.equals(branchId)),
            ))
          .getSingle();
  return (credits: row.read(credits) ?? 0, taxCredits: row.read(taxCredits) ?? 0, refunds: row.read(refunds) ?? 0);
}

Future<({SaleEntry sale, List<SaleItemEntry> items})> loadEffectiveSalePrices(
  AppDatabase db,
  SaleEntry source,
) async {
  final items = await (db.select(
    db.saleItems,
  )..where((item) => item.saleId.equals(source.id))).get();
  final revision = await _latestPriceRevision(
    db,
    kind: 'sale',
    invoiceId: source.id,
    merchantId: source.merchantId,
    branchId: source.branchId,
  );
  if (revision == null) return (sale: source, items: items);
  final effective = InvoiceRevisionSnapshot.decode(revision.afterSnapshot);
  final byId = {for (final line in effective.lines) line['id']: line};
  return (
    sale: source.copyWith(
      subtotal: effective.invoice['subtotal'] as int,
      taxAmount: effective.invoice['taxAmount'] as int,
      totalAmount: effective.invoice['totalAmount'] as int,
    ),
    items: [for (final item in items) _effectiveSaleLine(item, byId[item.id]!)],
  );
}

Future<({PurchaseEntry purchase, List<PurchaseItemEntry> items})>
loadEffectivePurchasePrices(AppDatabase db, PurchaseEntry source) async {
  final items =
      await (db.select(db.purchaseItems)
            ..where((item) => item.purchaseId.equals(source.id))
            ..orderBy([(item) => OrderingTerm.asc(item.createdAt)]))
          .get();
  final revision = await _latestPriceRevision(
    db,
    kind: 'purchase',
    invoiceId: source.id,
    merchantId: source.merchantId,
    branchId: source.branchId,
  );
  if (revision == null) return (purchase: source, items: items);
  final effective = InvoiceRevisionSnapshot.decode(revision.afterSnapshot);
  final byId = {for (final line in effective.lines) line['id']: line};
  return (
    purchase: source.copyWith(
      subtotal: effective.invoice['subtotal'] as int,
      taxAmount: effective.invoice['taxAmount'] as int,
      totalAmount: effective.invoice['totalAmount'] as int,
    ),
    items: [
      for (final item in items) _effectivePurchaseLine(item, byId[item.id]!),
    ],
  );
}

Future<InvoiceRevisionEntry?> _latestPriceRevision(
  AppDatabase db, {
  required String kind,
  required String invoiceId,
  required String merchantId,
  required String branchId,
}) =>
    (db.select(db.invoiceRevisions)
          ..where(
            (row) =>
                row.invoiceKind.equals(kind) &
                row.invoiceId.equals(invoiceId) &
                row.merchantId.equals(merchantId) &
                row.branchId.equals(branchId) &
                row.creditAmount.isNotNull(),
          )
          ..orderBy([(row) => OrderingTerm.desc(row.revisionNumber)])
          ..limit(1))
        .getSingleOrNull();

SaleItemEntry _effectiveSaleLine(
  SaleItemEntry item,
  Map<String, Object?> line,
) => item.copyWith(
  unitPrice: line['unitPrice'] as int,
  totalPrice: line['totalPrice'] as int,
  lineTaxAmount: Value(line['lineTaxAmount'] as int?),
  lineNetAmount: Value(line['lineNetAmount'] as int?),
  unitNetPrice: Value(line['unitNetPrice'] as int?),
  unitGrossPrice: Value(line['unitGrossPrice'] as int?),
);

PurchaseItemEntry _effectivePurchaseLine(
  PurchaseItemEntry item,
  Map<String, Object?> line,
) => item.copyWith(
  unitCost: line['unitCost'] as int,
  totalCost: line['totalCost'] as int,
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

InvoiceRevisionSnapshot snapshotPurchase(
  PurchaseEntry purchase,
  List<PurchaseItemEntry> items, {
  required String? notes,
}) => InvoiceRevisionSnapshot(
  invoice: purchase.toJson(),
  notes: notes,
  lines: [
    for (final item in (List.of(items)..sort((a, b) => a.id.compareTo(b.id))))
      item.toJson(),
  ],
);

class InvoicePriceRevisionChange {
  const InvoicePriceRevisionChange(
    this.after,
    this.originalUnitPrice,
    this.originalNet,
    this.netCredit,
    this.taxCredit,
  );

  final InvoiceRevisionSnapshot after;
  final int originalUnitPrice, originalNet, netCredit, taxCredit;
  int get credit => netCredit + taxCredit;
}

InvoicePriceRevisionChange lowerInvoiceLinePrice(
  InvoiceRevisionSnapshot before,
  String itemId,
  int newPrice, {
  bool purchase = false,
}) {
  final index = before.lines.indexWhere((line) => line['id'] == itemId);
  if (index < 0) {
    throw StateError(
      l10n('البند غير موجود في الفاتورة', 'Item not found on the invoice'),
    );
  }
  final line = before.lines[index];
  final priceKey = purchase ? 'unitCost' : 'unitPrice';
  final lineTotalKey = purchase ? 'totalCost' : 'totalPrice';
  final unitPrice = line[priceKey] as int;
  if (newPrice < 0 || newPrice >= unitPrice) {
    throw StateError(
      l10n(
        'أدخل سعرًا أقل من السعر الحالي للبند',
        'Enter a price lower than the current line price',
      ),
    );
  }
  final quantity = line['quantityValue'] as int;
  final scale = line['quantityScale'] as int;
  final lineDiscount = line['discountAmount'] as int;
  final invoiceTax = before.invoice['taxAmount'] as int;
  final invoiceDiscount = before.invoice['discountAmount'] as int;
  final previousQuote = line[lineTotalKey] as int;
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
      l10n(
        'بيانات الخصم أو الضريبة الأصلية تحتاج مراجعة قبل التصحيح',
        'Original discount or tax data needs review before correction',
      ),
    );
  }
  final allocatedDiscount = share ?? 0;
  BigInt extended(int price) =>
      BigInt.from(price) * BigInt.from(quantity) ~/ BigInt.from(scale);
  if (extended(unitPrice) - BigInt.from(lineDiscount) !=
      BigInt.from(previousQuote)) {
    throw StateError(
      l10n(
        'سعر البند الأصلي لا يطابق كميته وخصمه',
        'Original line price does not match its quantity and discount',
      ),
    );
  }
  final revisedQuote = MoneyAccountLedger.checkedMinorUnits(
    extended(newPrice) - BigInt.from(lineDiscount),
  );
  if (revisedQuote < allocatedDiscount) {
    throw StateError(
      l10n(
        'السعر الجديد لا يغطي الخصومات المسجّلة على البند',
        'New price does not cover the discounts recorded on the line',
      ),
    );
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
    throw StateError(
      l10n(
        'ضريبة البند الأصلية لا تطابق لقطة الفاتورة',
        'Original line tax does not match the invoice snapshot',
      ),
    );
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
    throw StateError(
      l10n(
        'فرق السعر لا يطابق إجمالي الفاتورة الأصلي',
        'Price difference does not match the original invoice total',
      ),
    );
  }

  return InvoicePriceRevisionChange(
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
          priceKey: newPrice,
          lineTotalKey: revisedQuote,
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
    original.netAmount,
    netCredit,
    taxCredit,
  );
}
