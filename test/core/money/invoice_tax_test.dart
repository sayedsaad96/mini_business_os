import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';

void main() {
  test('mixed tax applies the entire discount before calculating tax', () {
    final quote = calculateInvoiceTax(
      invoiceDiscount: 1,
      lines: const [
        InvoiceTaxLine(
          unitPrice: 1100,
          quotedSubtotal: 1100,
          rule: InvoiceTaxRule(
            mode: InvoiceTaxMode.inclusive,
            rateBasisPoints: 1000,
          ),
        ),
        InvoiceTaxLine(
          unitPrice: 1100,
          quotedSubtotal: 1100,
          rule: InvoiceTaxRule(
            mode: InvoiceTaxMode.exclusive,
            rateBasisPoints: 2000,
          ),
        ),
        InvoiceTaxLine(unitPrice: 1100, quotedSubtotal: 1100),
      ],
    )!;
    expect(quote.lines.map((line) => line.discountShare), [0, 1, 0]);
    expect(quote.lines.map((line) => line.netAmount), [1000, 1099, 1100]);
    expect(quote.lines.map((line) => line.taxAmount), [100, 220, 0]);
    expect(quote.lines.map((line) => line.taxableBase), [1000, 1099, 0]);
    expect(quote.lines.map((line) => line.unitNetPrice), [1000, 1100, 1100]);
    expect(quote.lines.map((line) => line.unitGrossPrice), [1100, 1320, 1100]);
    expect(quote.subtotal, 3200);
    expect(quote.taxAmount, 320);
    expect(quote.total, 3519);
  });

  test('an unconfigured invoice keeps legacy pricing and rejects invalid explicit rates', () {
    expect(
      calculateInvoiceTax(
        invoiceDiscount: 0,
        lines: const [InvoiceTaxLine(unitPrice: 100, quotedSubtotal: 100)],
      ),
      isNull,
    );
    expect(
      () => calculateInvoiceTax(
        invoiceDiscount: 0,
        lines: const [
          InvoiceTaxLine(
            unitPrice: 100,
            quotedSubtotal: 100,
            rule: InvoiceTaxRule(
              mode: InvoiceTaxMode.exempt,
              rateBasisPoints: 1,
            ),
          ),
        ],
      ),
      throwsArgumentError,
    );
  });
}
