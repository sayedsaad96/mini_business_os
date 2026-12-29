import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/app_strings.dart';
import '../design/app_colors.dart';
import '../design/app_icons.dart';
import '../design/design_tokens.dart';

/// Opens the camera on Android. Other platforms (and denied/unavailable camera
/// states) offer inline manual entry while returning to the caller unchanged.
Future<String?> scanWithCamera(BuildContext context, {bool qrOnly = false}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => _CameraScannerScreen(qrOnly: qrOnly)),
  );
}

class _CameraScannerScreen extends StatefulWidget {
  const _CameraScannerScreen({required this.qrOnly});
  final bool qrOnly;

  @override
  State<_CameraScannerScreen> createState() => _CameraScannerScreenState();
}

class _CameraScannerScreenState extends State<_CameraScannerScreen> {
  MobileScannerController? _controller;
  final TextEditingController _manualController = TextEditingController();
  bool _completed = false;
  bool _manualMode = false;

  @override
  void dispose() {
    _controller?.dispose();
    _manualController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (!mounted || _completed || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue?.trim();
      if (code != null && code.isNotEmpty) {
        _completed = true;
        Navigator.of(context).pop(code);
        return;
      }
    }
  }

  void _submitManualCode() {
    final trimmed = _manualController.text.trim();
    if (trimmed.isEmpty || _completed) return;
    _completed = true;
    Navigator.of(context).pop(trimmed);
  }

  Widget _buildManualEntryView(BuildContext context, String message) {
    final semantic = AppSemanticColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(AppIcons.qrCode, size: 48, color: semantic.textSecondary),
              const SizedBox(height: AppSpacing.md),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  color: semantic.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('camera-scanner-manual-input'),
                controller: _manualController,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'أدخل الباركود أو الرمز يدوياً',
                    'Enter barcode or code manually',
                  ),
                  prefixIcon: const Icon(AppIcons.edit),
                ),
                onSubmitted: (_) => _submitManualCode(),
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(context.tr('رجوع', 'Back')),
                  ),
                  FilledButton(
                    key: const Key('camera-scanner-manual-submit'),
                    onPressed: _submitManualCode,
                    child: Text(context.tr('تأكيد الرمز', 'Submit Code')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final supported =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('المسح بالكاميرا', 'Scan with camera')),
        actions: [
          if (supported && !_manualMode)
            IconButton(
              tooltip: context.tr('إدخال يدوي', 'Manual entry'),
              icon: const Icon(AppIcons.edit),
              onPressed: () => setState(() => _manualMode = true),
            ),
        ],
      ),
      body: supported && !_manualMode
          ? MobileScanner(
              controller: _controller ??= MobileScannerController(
                formats: widget.qrOnly ? [BarcodeFormat.qrCode] : [],
              ),
              onDetect: _onDetect,
              errorBuilder: (context, error) => _buildManualEntryView(
                context,
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? context.tr(
                        'تم رفض إذن الكاميرا. أدخل الرمز يدوياً أو ارجع.',
                        'Camera permission denied. Enter the code manually or go back.',
                      )
                    : context.tr(
                        'الكاميرا غير متاحة. أدخل الرمز يدوياً أو ارجع.',
                        'Camera unavailable. Enter the code manually or go back.',
                      ),
              ),
            )
          : _buildManualEntryView(
              context,
              _manualMode
                  ? context.tr(
                      'أدخل الباركود أو الرمز يدوياً للمتابعة.',
                      'Enter the barcode or code manually to continue.',
                    )
                  : context.tr(
                      'الكاميرا غير متاحة على هذا الجهاز. أدخل الرمز يدوياً.',
                      'Camera unavailable on this device. Enter the code manually.',
                    ),
            ),
    );
  }
}
