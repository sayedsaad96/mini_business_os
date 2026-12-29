import '../quantity/stock_valuation.dart';
import 'invoice_line_amounts.dart';
import '../l10n/app_locale_state.dart';
import 'money.dart';

enum InvoiceTaxMode { exempt, exclusive, inclusive }

class InvoiceTaxRule {
  const InvoiceTaxRule({required this.mode, required this.rateBasisPoints});

  static const maxRateBasisPoints = 10000;
  static const exempt = InvoiceTaxRule(
    mode: InvoiceTaxMode.exempt,
    rateBasisPoints: 0,
  );

  static InvoiceTaxRule? fromStorage(String? mode, int? rate) =>
      mode == null || rate == null
      ? null
      : InvoiceTaxRule(
          mode: InvoiceTaxMode.values.byName(mode),
          rateBasisPoints: rate,
        );

  final InvoiceTaxMode mode;
  final int rateBasisPoints;
}

class InvoiceTaxLine {
  const InvoiceTaxLine({
    required this.unitPrice,
    required this.quotedSubtotal,
    this.rule,
  });

  final int unitPrice, quotedSubtotal;
  final InvoiceTaxRule? rule;

  InvoiceLineTax calculate(int discountShare) {
    final taxRule = rule ?? InvoiceTaxRule.exempt;
    final rate = taxRule.rateBasisPoints;
    if (rate < 0 ||
        rate > InvoiceTaxRule.maxRateBasisPoints ||
        (taxRule.mode == InvoiceTaxMode.exempt && rate != 0) ||
        unitPrice < 0 ||
        discountShare < 0 ||
        discountShare > quotedSubtotal) {
      throw ArgumentError(
        l10n(
          'إعداد الضريبة أو الخصم للبند غير صالح',
          'Invalid line tax or discount configuration',
        ),
      );
    }
    final discounted = quotedSubtotal - discountShare;
    final inclusive = taxRule.mode == InvoiceTaxMode.inclusive;
    final denominator = BigInt.from(10000 + (inclusive ? rate : 0));
    int taxOn(int amount) => StockValuation.roundRatio(
      BigInt.from(amount) * BigInt.from(rate),
      denominator,
    ).toInt();
    final tax = taxOn(discounted);
    final unitTax = taxOn(unitPrice);
    return InvoiceLineTax(
      rule: taxRule,
      discountShare: discountShare,
      unitNetPrice: inclusive ? unitPrice - unitTax : unitPrice,
      unitGrossPrice: inclusive
          ? unitPrice
          : _minor(BigInt.from(unitPrice) + BigInt.from(unitTax)),
      netAmount: inclusive ? discounted - tax : discounted,
      taxAmount: tax,
    );
  }
}

class InvoiceLineTax {
  const InvoiceLineTax({
    required this.rule,
    required this.discountShare,
    required this.unitNetPrice,
    required this.unitGrossPrice,
    required this.netAmount,
    required this.taxAmount,
  });

  final InvoiceTaxRule rule;
  final int discountShare, unitNetPrice, unitGrossPrice, netAmount, taxAmount;

  int get taxableBase => rule.mode == InvoiceTaxMode.exempt ? 0 : netAmount;
}

class InvoiceTaxQuote {
  const InvoiceTaxQuote._(
    this.lines,
    this.subtotal,
    this.taxAmount,
    this.total,
  );

  final List<InvoiceLineTax> lines;
  final int subtotal, taxAmount, total;

  bool matches({
    required int subtotal,
    required int taxAmount,
    required int total,
  }) =>
      this.subtotal == subtotal &&
      this.taxAmount == taxAmount &&
      this.total == total;
}

InvoiceTaxQuote? calculateInvoiceTax({
  required List<InvoiceTaxLine> lines,
  required int invoiceDiscount,
}) {
  if (lines.every((line) => line.rule == null)) return null;
  final shares = calculateInvoiceLineAmounts(
    lineSubtotals: [for (final line in lines) line.quotedSubtotal],
    invoiceDiscount: invoiceDiscount,
    invoiceTax: 0,
  );
  final amounts = <InvoiceLineTax>[];
  var net = BigInt.zero;
  var tax = BigInt.zero;
  for (final (index, line) in lines.indexed) {
    final amount = line.calculate(shares[index].discountShare);
    amounts.add(amount);
    net += BigInt.from(amount.netAmount);
    tax += BigInt.from(amount.taxAmount);
  }
  return InvoiceTaxQuote._(
    List.unmodifiable(amounts),
    _minor(net + BigInt.from(invoiceDiscount)),
    _minor(tax),
    _minor(net + tax),
  );
}

Money limitInvoiceDiscount(Money discount, Iterable<Money> quotedAmounts) {
  final max = quotedAmounts.fold(
    Money.zero(currency: discount.currency),
    (sum, amount) => sum + amount,
  );
  return discount > max ? max : discount.clampAtZero();
}

int _minor(BigInt amount) {
  if (!amount.isValidInt) {
    throw RangeError(
      l10n(
        'قيمة الفاتورة تتجاوز الحد المسموح',
        'Invoice amount exceeds the supported limit',
      ),
    );
  }
  return amount.toInt();
}
