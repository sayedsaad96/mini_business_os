import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/documents/tcp_receipt_printer_service.dart';

class ThermalPrinterSettingsDialog extends StatefulWidget {
  const ThermalPrinterSettingsDialog({
    super.key,
    required this.settings,
    this.initial,
  });

  final ThermalPrinterSettings settings;
  final ThermalPrinterEndpoint? initial;

  @override
  State<ThermalPrinterSettingsDialog> createState() =>
      _ThermalPrinterSettingsDialogState();
}

class _ThermalPrinterSettingsDialogState
    extends State<ThermalPrinterSettingsDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _host;
  late final TextEditingController _port;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.initial?.host ?? '');
    _port = TextEditingController(
      text: (widget.initial?.port ?? 9100).toString(),
    );
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.settings.save(
        ThermalPrinterEndpoint(_host.text.trim(), int.parse(_port.text.trim())),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = context.tr(
            'تعذر حفظ إعدادات الطابعة.',
            'Could not save printer settings.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      context.tr('إعداد الطابعة الحرارية', 'Thermal printer settings'),
    ),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr(
              'تُحفظ هذه الإعدادات على هذا الجهاز.',
              'These settings are saved on this device.',
            ),
          ),
          TextFormField(
            key: const Key('thermal-printer-host'),
            controller: _host,
            decoration: InputDecoration(
              labelText: context.tr(
                'عنوان IP أو اسم المضيف',
                'IP address or hostname',
              ),
            ),
            validator: (value) =>
                ThermalPrinterEndpoint.validHost((value ?? '').trim())
                ? null
                : context.tr('أدخل عنواناً صالحاً.', 'Enter a valid address.'),
          ),
          TextFormField(
            key: const Key('thermal-printer-port'),
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: context.tr('المنفذ', 'Port'),
            ),
            validator: (value) {
              final port = int.tryParse((value ?? '').trim());
              return port != null && port >= 1 && port <= 65535
                  ? null
                  : context.tr(
                      'أدخل منفذاً من 1 إلى 65535.',
                      'Enter a port from 1 to 65535.',
                    );
            },
          ),
          if (_error != null) Text(_error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        child: Text(context.tr('إلغاء', 'Cancel')),
      ),
      TextButton(
        onPressed: _saving ? null : _save,
        child: Text(context.tr('حفظ', 'Save')),
      ),
    ],
  );
}
