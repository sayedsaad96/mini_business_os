import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/documents/tcp_receipt_printer_service.dart';

class _Settings extends ThermalPrinterSettings {
  const _Settings(this.endpoint);
  final ThermalPrinterEndpoint? endpoint;
  @override
  Future<ThermalPrinterEndpoint?> load() async => endpoint;
}

void main() {
  test('sends the exact receipt bytes to a TCP printer', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final received = <int>[];
    final done = server.first.then((client) async {
      await for (final bytes in client) {
        received.addAll(bytes);
      }
    });
    final printer = TcpReceiptPrinterService(
      settings: _Settings(ThermalPrinterEndpoint('127.0.0.1', server.port)),
    );
    final bytes = Uint8List.fromList([27, 64, 65, 10, 29, 86, 0]);
    final outcome = await printer.printReceipt(bytes);
    await done.timeout(const Duration(seconds: 5));
    expect(outcome.status, PrinterOutcomeStatus.printed);
    expect(received, bytes);
  });

  test('reports a missing printer configuration', () async {
    final outcome = await const TcpReceiptPrinterService(
      settings: _Settings(null),
    ).printReceipt(Uint8List(0));
    expect(outcome.status, PrinterOutcomeStatus.printerDisconnected);
  });

  test('reports an offline printer without claiming success', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    final outcome = await TcpReceiptPrinterService(
      settings: _Settings(ThermalPrinterEndpoint('127.0.0.1', port)),
    ).printReceipt(Uint8List.fromList([27, 64]));
    expect(outcome.status, PrinterOutcomeStatus.printerDisconnected);
  });
}
