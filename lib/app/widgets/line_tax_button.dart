import 'package:material_ui/material_ui.dart';

import '../../core/design/app_icons.dart';
import '../../core/money/invoice_tax.dart';
import '../../core/quantity/quantity_input.dart';
import '../app_strings.dart';

/// Compact control for the tax treatment of one invoice line.
class LineTaxButton extends StatelessWidget {
  const LineTaxButton({super.key, required this.rule, required this.onChanged});

  final InvoiceTaxRule? rule;
  final ValueChanged<InvoiceTaxRule?> onChanged;

  @override
  Widget build(BuildContext context) {
    final pct = context.isEnglish ? '%' : '٪';
    final label = switch (rule?.mode) {
      null => context.tr('ضريبة البند: غير محددة', 'Line tax: Unspecified'),
      InvoiceTaxMode.exempt => context.tr('ضريبة البند: معفى', 'Line tax: Exempt'),
      InvoiceTaxMode.exclusive => context.tr(
        'ضريبة مضافة ${_rate(rule!.rateBasisPoints)}$pct',
        'Tax excl. ${_rate(rule!.rateBasisPoints)}$pct',
      ),
      InvoiceTaxMode.inclusive => context.tr(
        'ضريبة شاملة ${_rate(rule!.rateBasisPoints)}$pct',
        'Tax incl. ${_rate(rule!.rateBasisPoints)}$pct',
      ),
    };
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _LineTaxDialog(rule: rule, onChanged: onChanged),
      ),
      icon: const Icon(AppIcons.percent, size: 16),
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
  String? _errorAr;
  String? _errorEn;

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
        setState(() {
          _errorAr = 'أدخل نسبة من 0 إلى 100 بحد أقصى منزلتين عشريتين';
          _errorEn = 'Enter a rate from 0 to 100 with up to 2 decimals';
        });
        return;
      }
    }
    widget.onChanged(InvoiceTaxRule(mode: _mode!, rateBasisPoints: rate));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final pct = strings.isEnglish ? '%' : '٪';
    return AlertDialog(
      title: Text(strings.tr('ضريبة البند', 'Line Tax')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<InvoiceTaxMode?>(
              initialValue: _mode,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: strings.tr(
                  'طريقة احتساب الضريبة',
                  'Tax Calculation Method',
                ),
              ),
              items: [
                DropdownMenuItem(
                  value: null,
                  child: Text(strings.tr('غير محددة', 'Unspecified')),
                ),
                DropdownMenuItem(
                  value: InvoiceTaxMode.exempt,
                  child: Text(strings.tr('معفى', 'Exempt')),
                ),
                DropdownMenuItem(
                  value: InvoiceTaxMode.exclusive,
                  child: Text(strings.tr('مضافة إلى السعر', 'Exclusive')),
                ),
                DropdownMenuItem(
                  value: InvoiceTaxMode.inclusive,
                  child: Text(strings.tr('شاملة في السعر', 'Inclusive')),
                ),
              ],
              onChanged: (value) => setState(() {
                _mode = value;
                _errorAr = null;
                _errorEn = null;
              }),
            ),
            if (_mode != null && _mode != InvoiceTaxMode.exempt) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _rateController,
                maxLength: 8,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: strings.tr('نسبة الضريبة', 'Tax Rate'),
                  suffixText: pct,
                  errorText: _errorAr != null && _errorEn != null
                      ? strings.tr(_errorAr!, _errorEn!)
                      : null,
                ),
                onChanged: (_) {
                  if (_errorAr != null) {
                    setState(() {
                      _errorAr = null;
                      _errorEn = null;
                    });
                  }
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(strings.save)),
      ],
    );
  }
}
