import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/documents/document_text.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';

import '../../support/pdf_text_probe.dart';

BusinessDocumentSnapshot _snapshot({required DocumentLanguage language}) {
  final arabic = language == DocumentLanguage.arabic;
  return BusinessDocumentSnapshot(
    docType: 'sale',
    branchId: 'branch-1',
    businessName: 'تجارة النور',
    branchName: arabic ? 'الفرع الرئيسي' : 'Main Branch',
    taxNumber: '123-456-789',
    documentNumber: 'INV-0099',
    issuedAt: DateTime(2026, 12, 25, 22, 30),
    partyName: 'عميل نقدي عام',
    lines: [
      DocumentLineItem(
        name: 'قماش حرير أزرق فاخر',
        unit: arabic ? 'قطعة' : 'pc',
        quantityDisplay: '1',
        unitPrice: const Money(20000),
        lineTotal: const Money(20000),
      ),
      DocumentLineItem(
        name: 'T-Shirt أحمر XL',
        unit: 'pc',
        quantityDisplay: '2',
        unitPrice: const Money(4000),
        lineTotal: const Money(8000),
      ),
    ],
    subtotal: const Money(28000),
    discountAmount: Money.zero(),
    taxAmount: const Money(2800),
    totalAmount: const Money(30800),
    paidAmount: const Money(30800),
    remainingAmount: Money.zero(),
    notes: 'اتصل بـ 0100-123-4567 قبل 25-12-2026',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('document text direction analysis', () {
    test('isolates identifiers that carry digits, nothing else', () {
      expect(isolateIdentifiers('الرقم الضريبي: 123-456-789'), [
        'الرقم الضريبي: ',
        '123-456-789',
      ]);
      expect(isolateIdentifiers('اتصل بـ 0100-123-4567 قبل 25-12-2026'), [
        'اتصل بـ ',
        '0100-123-4567',
        ' قبل ',
        '25-12-2026',
      ]);
      expect(isolateIdentifiers('رقم: INV-0099'), ['رقم: ', 'INV-0099']);
      // Plain numbers and letter-only names are already laid out correctly.
      expect(isolateIdentifiers('قماش حرير أزرق فاخر (1 pc)'), [
        'قماش حرير أزرق فاخر (1 pc)',
      ]);
      expect(isolateIdentifiers('T-Shirt أحمر'), ['T-Shirt أحمر']);
      // A closing full stop is not part of the number.
      expect(isolateIdentifiers('تم الدفع 500.'), ['تم الدفع 500.']);
    });

    test('decides the reading direction from the first strong character', () {
      expect(startsRightToLeft('تجارة النور'), isTrue);
      expect(startsRightToLeft('عميل نقدي عام'), isTrue);
      expect(startsRightToLeft('123 قطعة'), isTrue);
      expect(startsRightToLeft('T-Shirt أحمر'), isFalse);
      expect(startsRightToLeft('Party: عميل'), isFalse);
      expect(startsRightToLeft('INV-0099'), isFalse);
    });

    test('splits an English sentence around its Arabic words', () {
      expect(directionalRuns('Called تم التأكيد, and then shipped'), [
        (text: 'Called ', rtl: false),
        (text: 'تم التأكيد, ', rtl: true),
        (text: 'and then shipped', rtl: false),
      ]);
      // A Latin word starts its own run, as in a left-to-right paragraph.
      expect(directionalRuns('Sold قماش 3 pc اليوم ok'), [
        (text: 'Sold ', rtl: false),
        (text: 'قماش 3 ', rtl: true),
        (text: 'pc ', rtl: false),
        (text: 'اليوم ', rtl: true),
        (text: 'ok', rtl: false),
      ]);
    });
  });

  group('Arabic PDF documents', () {
    late PdfTextPage page;

    setUpAll(() async {
      const service = BusinessDocumentService();
      final bytes = await service.buildPdf(
        _snapshot(language: DocumentLanguage.arabic),
        format: DocumentPaperFormat.thermal80mm,
        language: DocumentLanguage.arabic,
      );
      page = readPdfPages(bytes).single;
    });

    test('embed the bundled Cairo faces only, bold included', () {
      expect(page.fonts, {'Cairo-Regular', 'Cairo-Bold'});
      final title = page.lineContaining('تجارة');
      expect(title.map((i) => i.font), everyElement('Cairo-Bold'));
      expect(
        page.lineContaining('الفرع').map((i) => i.font),
        everyElement('Cairo-Regular'),
      );
      expect(
        page.lineContaining('الإجمالي').map((i) => i.font),
        everyElement('Cairo-Bold'),
      );
    });

    test('draw Arabic words shaped and read them right-to-left', () {
      final title = page.lineContaining('تجارة');
      expect(title.map((i) => i.logical), ['النور', 'تجارة']);
      expect(title.map((i) => i.isShaped), everyElement(isTrue));
      // The first word of the name sits to the right of the second.
      expect(title.last.x, greaterThan(title.first.end));

      expect(page.lineContaining('عميل').map((i) => i.logical), [
        'عام',
        'نقدي',
        'عميل',
        'الطرف:',
      ]);
      expect(page.lineContaining('الفرع').map((i) => i.logical), [
        'الرئيسي',
        'الفرع',
      ]);
    });

    test('keep identifiers exactly as written inside Arabic sentences', () {
      expect(page.lineContaining('123-456-789').map((i) => i.logical), [
        '123-456-789',
        'الضريبي:',
        'الرقم',
      ]);
      // The document number and the date keep their own order: the date
      // sits at the far left, the number between it and its label.
      expect(page.lineContaining('INV-0099').map((i) => i.logical), [
        '2026/12/25',
        '22:30',
        'INV-0099',
        'رقم:',
      ]);
      final notes = page.lineContaining('0100-123-4567');
      expect(notes.map((i) => i.logical), [
        '25-12-2026',
        'قبل',
        '0100-123-4567',
        'بـ',
        'اتصل',
        'ملاحظات:',
      ]);
      // The identifiers are drawn as single unbroken words.
      expect(notes.map((i) => i.text), contains('0100-123-4567'));
      expect(notes.map((i) => i.text), contains('25-12-2026'));
      expect(page.items.any((i) => i.text.contains('789-456-123')), isFalse);
    });

    test('draw the bold total line with real Arabic glyphs', () {
      final total = page.lineContaining('الإجمالي');
      expect(total.map((i) => i.logical), ['ج.م', '308.00', 'الإجمالي']);
      expect(total.first.width, greaterThan(4));
      expect(total.last.width, greaterThan(15));
    });

    test('stamp a cancelled document and draw a sales return', () async {
      const service = BusinessDocumentService();
      final base = _snapshot(language: DocumentLanguage.arabic);
      final cancelled = readPdfPages(
        await service.buildPdf(
          BusinessDocumentSnapshot(
            docType: base.docType,
            branchId: base.branchId,
            businessName: base.businessName,
            documentNumber: base.documentNumber,
            issuedAt: base.issuedAt,
            lines: base.lines,
            subtotal: base.subtotal,
            discountAmount: base.discountAmount,
            taxAmount: base.taxAmount,
            totalAmount: base.totalAmount,
            isCancelled: true,
          ),
          format: DocumentPaperFormat.thermal80mm,
          language: DocumentLanguage.arabic,
        ),
      ).single;
      final stamp = cancelled.lineContaining('ملغى');
      expect(stamp.map((i) => i.logical), ['***', 'ملغى', 'مستند', '***']);
      expect(stamp.map((i) => i.isShaped), [true, true, true, true]);
      expect(stamp.map((i) => i.font), everyElement('Cairo-Bold'));

      final returned = readPdfPages(
        await service.buildPdf(
          service.returnSnapshot(
            record: ReturnRecord(
              id: 'return-1',
              merchantId: 'merchant',
              branchId: 'branch-1',
              returnNumber: 'RET-0007',
              returnType: ReturnType.saleReturn,
              partyId: 'customer-1',
              partyName: 'شركة النيل للتجارة',
              subtotal: const Money(5000),
              totalAmount: const Money(5000),
              refundMethod: RefundMethod.cash,
              createdAt: DateTime(2026, 12, 26, 9, 0),
              notes: 'مرتجع مرجع INV-0099',
              items: [
                ReturnItemRecord(
                  id: 'return-item-1',
                  returnId: 'return-1',
                  productId: 'fabric',
                  productName: 'قماش حرير أزرق',
                  unitName: 'متر',
                  quantity: const Quantity(2),
                  unitCost: const Money(2000),
                  unitPrice: const Money(2500),
                  totalAmount: const Money(5000),
                ),
              ],
            ),
            businessName: 'تجارة النور',
          ),
          format: DocumentPaperFormat.a4,
          language: DocumentLanguage.arabic,
        ),
      ).single;
      expect(returned.lineContaining('الطرف').map((i) => i.logical), [
        'للتجارة',
        'النيل',
        'شركة',
        'الطرف:',
      ]);
      // "(2 متر)" is drawn as one balanced bracket pair: the unit keeps the
      // opening bracket and the number the closing one.
      expect(returned.lineContaining('قماش').map((i) => i.logical), [
        'ج.م',
        '50.00',
        'متر)',
        '2)',
        'أزرق',
        'حرير',
        'قماش',
      ]);
      expect(returned.lineContaining('ملاحظات').map((i) => i.logical), [
        'INV-0099',
        'مرجع',
        'مرتجع',
        'ملاحظات:',
      ]);
      expect(returned.fonts, {'Cairo-Regular', 'Cairo-Bold'});
    });
  });

  group('English PDF documents with Arabic names', () {
    late PdfTextPage page;

    setUpAll(() async {
      const service = BusinessDocumentService();
      final bytes = await service.buildPdf(
        _snapshot(language: DocumentLanguage.english),
        format: DocumentPaperFormat.thermal80mm,
        language: DocumentLanguage.english,
      );
      page = readPdfPages(bytes).single;
    });

    test('embed the bundled Cairo faces only', () {
      expect(page.fonts, {'Cairo-Regular', 'Cairo-Bold'});
    });

    test('draw an Arabic business name shaped and right-to-left', () {
      final title = page.lineContaining('تجارة');
      expect(title.map((i) => i.logical), ['النور', 'تجارة']);
      expect(title.map((i) => i.isShaped), everyElement(isTrue));
      expect(title.last.x, greaterThan(title.first.end));
      expect(title.map((i) => i.font), everyElement('Cairo-Bold'));
    });

    test('keep the English label on the left of an Arabic party name', () {
      final party = page.lineContaining('Party:');
      expect(party.map((i) => i.logical), ['Party:', 'عام', 'نقدي', 'عميل']);
      expect(party.skip(1).map((i) => i.isShaped), everyElement(isTrue));
      expect(party.first.end, lessThan(party[1].x));
      expect(party.first.x, lessThan(20));
    });

    test('keep the amount on the right of an Arabic line name', () {
      final line = page.lineContaining('قماش');
      expect(line.map((i) => i.logical), [
        '(pc',
        '1)',
        'فاخر',
        'أزرق',
        'حرير',
        'قماش',
        '200.00',
        'EGP',
      ]);
      final nameEnd = line.firstWhere((i) => i.logical == 'قماش').end;
      final amountStart = line.firstWhere((i) => i.logical == '200.00').x;
      expect(nameEnd, lessThan(amountStart));
    });

    test('lay a Latin-first name out left-to-right with its Arabic word', () {
      final line = page.lineContaining('T-Shirt');
      expect(line.map((i) => i.logical), [
        'T-Shirt',
        'أحمر',
        'XL',
        '(2',
        'pc)',
        '80.00',
        'EGP',
      ]);
      final positions = {for (final i in line) i.logical: i.x};
      expect(positions['T-Shirt']!, lessThan(positions['أحمر']!));
      expect(positions['أحمر']!, lessThan(positions['XL']!));
      expect(line.firstWhere((i) => i.logical == 'أحمر').isShaped, isTrue);
    });

    test('keep identifiers intact in the Arabic notes of an English page', () {
      final notes = page.lineContaining('0100-123-4567');
      final words = notes.map((i) => i.logical).toList();
      expect(words.indexOf('0100-123-4567'), lessThan(words.indexOf('بـ')));
      expect(words.indexOf('قبل'), lessThan(words.indexOf('0100-123-4567')));
      expect(words.indexOf('25-12-2026'), lessThan(words.indexOf('قبل')));
    });
  });
}
