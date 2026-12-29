import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../l10n/app_locale_state.dart';
import 'business_document_service.dart';

class ThermalPrinterEndpoint {
  const ThermalPrinterEndpoint(this.host, this.port);

  final String host;
  final int port;

  static bool validHost(String host) =>
      host.isNotEmpty && !RegExp(r'[\s/\\]').hasMatch(host);
}

/// Stores the endpoint on this device, independently of merchant settings.
class ThermalPrinterSettings {
  const ThermalPrinterSettings({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _hostKey = 'thermal_printer_tcp_host';
  static const _portKey = 'thermal_printer_tcp_port';

  Future<ThermalPrinterEndpoint?> load() async {
    final host = await _storage.read(key: _hostKey);
    final port = int.tryParse(await _storage.read(key: _portKey) ?? '');
    if (host == null ||
        !ThermalPrinterEndpoint.validHost(host) ||
        port == null ||
        port < 1 ||
        port > 65535) {
      return null;
    }
    return ThermalPrinterEndpoint(host, port);
  }

  Future<void> save(ThermalPrinterEndpoint endpoint) async {
    if (!ThermalPrinterEndpoint.validHost(endpoint.host) ||
        endpoint.port < 1 ||
        endpoint.port > 65535) {
      throw ArgumentError('Invalid printer endpoint');
    }
    await _storage.write(key: _hostKey, value: endpoint.host);
    await _storage.write(key: _portKey, value: endpoint.port.toString());
  }
}

/// Sends raw ESC/POS data to a network printer. A successful write confirms
/// delivery to the TCP stack, not that paper was physically printed.
class TcpReceiptPrinterService implements ReceiptPrinterService {
  const TcpReceiptPrinterService({
    this.settings = const ThermalPrinterSettings(),
    this.timeout = const Duration(seconds: 5),
  });

  final ThermalPrinterSettings settings;
  final Duration timeout;

  @override
  Future<PrinterOutcome> printReceipt(Uint8List escPosBytes) async {
    Socket? socket;
    try {
      final endpoint = await settings.load();
      if (endpoint == null) {
        return PrinterOutcome(
          status: PrinterOutcomeStatus.printerDisconnected,
          message: l10n(
            'اضبط عنوان الطابعة أولاً.',
            'Configure the printer address first.',
          ),
        );
      }
      socket = await Socket.connect(
        endpoint.host,
        endpoint.port,
        timeout: timeout,
      );
      socket.add(escPosBytes);
      await socket.flush().timeout(timeout);
      await socket.close().timeout(timeout);
      return PrinterOutcome(
        status: PrinterOutcomeStatus.printed,
        message: l10n(
          'تم إرسال الإيصال إلى الطابعة.',
          'Receipt sent to the printer.',
        ),
      );
    } on SocketException {
      return PrinterOutcome(
        status: PrinterOutcomeStatus.printerDisconnected,
        message: l10n(
          'تعذر إرسال الإيصال. تحقق من الطابعة قبل إعادة المحاولة.',
          'Could not send the receipt. Check the printer before retrying.',
        ),
      );
    } on TimeoutException {
      return PrinterOutcome(
        status: PrinterOutcomeStatus.printerDisconnected,
        message: l10n(
          'انتهت مهلة الطابعة. تحقق من الإيصال قبل إعادة المحاولة.',
          'Printer timed out. Check the receipt before retrying.',
        ),
      );
    } catch (_) {
      return PrinterOutcome(
        status: PrinterOutcomeStatus.error,
        message: l10n(
          'تعذر إرسال الإيصال إلى الطابعة.',
          'Could not send the receipt to the printer.',
        ),
      );
    } finally {
      socket?.destroy();
    }
  }
}
