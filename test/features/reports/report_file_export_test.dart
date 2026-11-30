import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/files/export_destination.dart';
import 'package:mini_business_os/features/reports/data/services/report_file_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CSV export preserves the UTF-8 BOM and quoted values', () {
    const csv = '\uFEFF"عميل، أ",123\r\n';
    expect(
      utf8.decode(ReportFileExport.csvBytes(csv).skip(3).toList()),
      csv.substring(1),
    );
    expect(ReportFileExport.csvBytes(csv).take(3), [0xef, 0xbb, 0xbf]);
  });

  test('PDF export produces a document from Arabic and quoted CSV', () async {
    final bytes = await ReportFileExport.pdfBytes(
      '\uFEFFالتقرير,القيمة\r\n"صنف, خاص",100\r\n',
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  test('destination receives the exact file name, type and bytes', () async {
    String? name;
    String? type;
    Uint8List? contents;
    final destination = ExportDestination.forTesting((n, t, b) async {
      name = n;
      type = t;
      contents = b;
      return ExportResult.saved;
    });
    final bytes = Uint8List.fromList([1, 2, 3]);
    expect(
      await destination.deliver(
        name: 'report.csv',
        mimeType: 'text/csv',
        bytes: bytes,
      ),
      ExportResult.saved,
    );
    expect(name, 'report.csv');
    expect(type, 'text/csv');
    expect(contents, bytes);
  });
}
