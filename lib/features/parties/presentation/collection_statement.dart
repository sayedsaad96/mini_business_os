import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/documents/document_text.dart';
import '../../../core/time/business_time_zone.dart';
import '../domain/services/collection_followup.dart';

String collectionAmount(int minor, String currency) =>
    '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')} $currency';
String civil(DateTime d) => d.toIso8601String().split('T').first;

/// Preview and PDF use the same authorized immutable data. Keep identifiers
/// and currency values in independent cells to preserve digit order in RTL.
class CollectionStatement {
  CollectionStatement(this.preview, this.english);
  final ReminderPreview preview;
  final bool english;
  String tr(String ar, String en) => english ? en : ar;
  String get title => tr('كشف متابعة السداد', 'Payment follow-up statement');
  List<(String, String)> get lines {
    final d = preview.debt;
    String money(int n) => collectionAmount(n, d.currency);
    final stamp = BusinessTimeZone.localTime(
      preview.asOf,
      d.zone,
    ).toString().substring(0, 16);
    return [
      (tr('العميل', 'Customer'), d.customerName),
      (tr('الفاتورة', 'Invoice'), d.invoiceNumber),
      (tr('تاريخ الكشف', 'As of'), stamp),
      (tr('توقيت الفرع', 'Time zone'), d.zone),
      (tr('الاستحقاق الأصلي', 'Original due date'), civil(d.dueDate)),
      if (d.promisedFor != null)
        (tr('موعد الوعد', 'Promised date'), civil(d.promisedFor!)),
      for (final p in preview.payments)
        (
          "${tr('سند قبض', 'Receipt')} · ${civil(BusinessTimeZone.dateAt(p.date, d.zone))}",
          money(p.amountMinor),
        ),
      (
        d.installmentId == null
            ? tr('رصيد الفاتورة', 'Invoice due')
            : tr('رصيد القسط', 'Installment due'),
        money(d.balanceMinor),
      ),
      if (d.promiseMinor != null)
        (tr('المتبقي من الوعد', 'Promise remaining'), money(d.remainingMinor)),
    ];
  }

  String get note => tr(
    'الكشف يخص هذا الاستحقاق فقط. يرجى مراجعتنا إذا تم السداد.',
    'This statement covers this obligation only. Please let us know if already paid.',
  );
  Future<Uint8List> pdf() async {
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Cairo-Regular.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Cairo-Bold.ttf'),
    );
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );
    pw.Widget text(String value, {double size = 11, bool strong = false}) =>
        documentText(
          value.replaceAll(RegExp(r'[\r\n\t]'), ' '),
          // The two-column canvas stays LTR for amounts and IDs. Ask the shared
          // renderer to apply an explicit RTL direction to Arabic cells.
          style: pw.TextStyle(
            fontSize: size,
            fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
          rtlDocument: false,
        );
    const accent = PdfColor.fromInt(0xff165d5a);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        header: (_) => pw.Column(
          crossAxisAlignment: english
              ? pw.CrossAxisAlignment.start
              : pw.CrossAxisAlignment.end,
          children: [
            text(preview.merchantName, strong: true, size: 14),
            text(title, strong: true, size: 20),
            pw.Divider(color: accent, thickness: 2),
            pw.SizedBox(height: 8),
          ],
        ),
        build: (_) => [
          for (final (label, value) in lines)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                vertical: 7,
                horizontal: 10,
              ),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.grey300),
                ),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  for (final cell
                      in (english ? [label, value] : [value, label]))
                    pw.Expanded(
                      child: pw.Align(
                        alignment: cell == (english ? label : value)
                            ? pw.Alignment.centerLeft
                            : pw.Alignment.centerRight,
                        child: text(cell, strong: cell == value),
                      ),
                    ),
                ],
              ),
            ),
          pw.SizedBox(height: 18),
          pw.Align(
            alignment: english
                ? pw.Alignment.centerLeft
                : pw.Alignment.centerRight,
            child: text(note, size: 10),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
