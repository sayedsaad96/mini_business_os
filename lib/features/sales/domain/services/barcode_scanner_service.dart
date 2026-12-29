import '../../../../core/l10n/app_locale_state.dart';

enum BarcodeScanStatus { scanned, permissionDenied, unavailable, cancelled }

class BarcodeScanResult {
  const BarcodeScanResult({
    required this.status,
    this.code,
    this.message,
  });

  final BarcodeScanStatus status;
  final String? code;
  final String? message;

  bool get hasCode => status == BarcodeScanStatus.scanned && code != null && code!.trim().isNotEmpty;
}

/// Abstracts hardware/camera barcode capture so POS can keep keyboard wedge
/// scanning always active, support Android camera plugins when installed, and
/// cleanly fall back to manual input if camera permission is denied or the
/// platform lacks a camera.
abstract interface class BarcodeScannerService {
  Future<BarcodeScanResult> scanCode();
}

/// Default offline-safe fallback when no native camera plugin is attached
/// (e.g. Windows desktop or builds awaiting Android camera provisioning).
class UnavailableCameraBarcodeScanner implements BarcodeScannerService {
  const UnavailableCameraBarcodeScanner({this.permissionDenied = false});

  final bool permissionDenied;

  @override
  Future<BarcodeScanResult> scanCode() async => permissionDenied
      ? BarcodeScanResult(
          status: BarcodeScanStatus.permissionDenied,
          message: l10n(
            'تم رفض إذن الكاميرا. يمكنك إدخال الباركود يدوياً.',
            'Camera permission denied. You can enter the barcode manually.',
          ),
        )
      : BarcodeScanResult(
          status: BarcodeScanStatus.unavailable,
          message: l10n(
            'كاميرا الباركود غير متاحة على هذا الجهاز. أدخل الباركود يدوياً.',
            'Barcode camera is unavailable on this device. Enter the barcode manually.',
          ),
        );
}
