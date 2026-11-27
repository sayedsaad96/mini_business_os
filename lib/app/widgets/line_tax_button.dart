import 'package:material_ui/material_ui.dart';

import '../../core/money/invoice_tax.dart';
import '../../core/quantity/quantity_input.dart';

/// Compact control for the tax treatment of one invoice line.
class LineTaxButton extends StatelessWidget {
  const LineTaxButton({super.key, required this.rule, required this.onChanged});

  final InvoiceTaxRule? rule;
  final ValueChanged<InvoiceTaxRule?> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = switch (rule?.mode) {
      null => 'ضريبة البند: غير محددة',
      InvoiceTaxMode.exempt => 'ضريبة البند: معفى',
      InvoiceTaxMode.exclusive =>
        'ضريبة مضافة ${_rate(rule!.rateBasisPoints)}٪',
      InvoiceTaxMode.inclusive =>
        'ضريبة شاملة ${_rate(rule!.rateBasisPoints)}٪',
    };
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _LineTaxDialog(rule: rule, onChanged: onChanged),
      ),
      icon: const Icon(Icons.percent, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: AlignmentDirectional.centerStart,
      ),
    );
  }
}

String _rate(int basisPoints) =>
    (basisPoints / 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

class _LineTaxDialog extends StatefulWidget {
  const _LineTaxDialog({required this.rule, required this.onChanged});
  final InvoiceTaxRule? rule;
  final ValueChanged<InvoiceTaxRule?> onChanged;

  @override
  State<_LineTaxDialog> createState() => _LineTaxDialogState();
}

class _LineTaxDialogState extends State<_LineTaxDialog> {
  late InvoiceTaxMode? _mode = widget.rule?.mode;
  late final TextEditingController _rateController = TextEditingController(
    text: widget.rule == null ? '' : _rate(widget.rule!.rateBasisPoints),
  );
  String? _error;

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  void _save() {
    if (_mode == null) {
      widget.onChanged(null);
      Navigator.pop(context);
      return;
    }
    var rate = 0;
    if (_mode != InvoiceTaxMode.exempt) {
      try {
        rate = parseQuantityInput(_rateController.text, scale: 100).rawValue;
        if (rate < 0 || rate > InvoiceTaxRule.maxRateBasisPoints) {
          throw ArgumentError();
        }
      } on ArgumentError {
        setState(
          () => _error = 'أدخل نسبة من 0 إلى 100 بحد أقصى منزلتين عشريتين',
        );
        return;
      }
    }
    widget.onChanged(InvoiceTaxRule(mode: _mode!, rateBasisPoints: rate));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: AlertDialog(
      title: const Text('ضريبة البند'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<InvoiceTaxMode?>(
              initialValue: _mode,
              decoration: const InputDecoration(
                labelText: 'طريقة احتساب الضريبة',
              ),
              items: const [
                DropdownMenuItem(value: null, child: Text('غير محددة')),
                DropdownMenuItem(
                  value: InvoiceTaxMode.exempt,
                  child: Text('معفى'),
                ),
                DropdownMenuItem(
                  value: InvoiceTaxMode.exclusive,
                  child: Text('مضافة إلى السعر'),
                ),
                DropdownMenuItem(
                  value: InvoiceTaxMode.inclusive,
                  child: Text('شاملة في السعر'),
                ),
              ],
              onChanged: (value) => setState(() {
                _mode = value;
                _error = null;
              }),
            ),
            if (_mode != null && _mode != InvoiceTaxMode.exempt)
              TextField(
                controller: _rateController,
                maxLength: 8,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'نسبة الضريبة',
                  suffixText: '٪',
                  errorText: _error,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _save, child: const Text('حفظ')),
      ],
    ),
  );
}
