import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/l10n/app_locale_state.dart';

/// Converts the same report data shown in CSV into portable files.
class ReportFileExport {
  static Uint8List csvBytes(String csv) => Uint8List.fromList(utf8.encode(csv));

  static Future<Uint8List> pdfBytes(String csv) async {
    final fontData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final font = pw.Font.ttf(fontData);
    final rows = const CsvDecoder(
      fieldDelimiter: ',',
      dynamicTyping: false,
    ).convert(csv.startsWith('\uFEFF') ? csv.substring(1) : csv);
    final document = pw.Document();
    final textDirection = AppLocaleState.isEnglish
        ? pw.TextDirection.ltr
        : pw.TextDirection.rtl;
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        maxPages: 1000,
        textDirection: textDirection,
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => [
          for (final row in rows)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                vertical: 4,
                horizontal: 6,
              ),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.grey300),
                ),
              ),
              child: pw.Text(
                row.map((cell) => cell.toString()).join('   |   '),
                textDirection: textDirection,
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
        ],
      ),
    );
    return document.save();
  }
}
