import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';

class ReturnQuantityButton extends StatelessWidget {
  const ReturnQuantityButton({
    super.key,
    required this.quantity,
    required this.unitName,
    this.onChanged,
  });

  final Quantity quantity;
  final String? unitName;
  final ValueChanged<Quantity>? onChanged;

  @override
  Widget build(BuildContext context) {
    final unit = unitName ?? '';
    final qty = quantity.toDisplayString();
    return Tooltip(
      message: context.tr('تعديل الكمية المرتجعة', 'Edit Return Quantity'),
      child: TextButton(
        onPressed: onChanged == null ? null : () => _edit(context),
        child: Text(unit.isNotEmpty ? '$qty $unit' : qty),
      ),
    );
  }

  Future<void> _edit(BuildContext context) async {
    final formKey = GlobalKey<FormState>();
    Quantity? value;
    final result = await showDialog<Quantity>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.l10n;
        return AlertDialog(
          scrollable: true,
          title: Text(strings.tr('تعديل الكمية المرتجعة', 'Edit Return Quantity')),
          content: Form(
            key: formKey,
            child: TextFormField(
              initialValue: quantity.toDisplayString(),
              autofocus: true,
              maxLength: 32,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.tr('الكمية', 'Quantity'),
              ),
              validator: (text) {
                try {
                  final entered = parseQuantityInput(
                    text ?? '',
                    scale: quantity.scale,
                  );
                  if (!entered.isPositive) {
                    return strings.tr(
                      'أدخل كمية أكبر من الصفر',
                      'Enter a quantity greater than zero',
                    );
                  }
                  value = entered;
                  return null;
                } on ArgumentError {
                  return strings.tr(
                    'أدخل كمية صالحة بهذه الوحدة',
                    'Enter a valid quantity for this unit',
                  );
                }
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings.tr('رجوع', 'Back')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, value);
                }
              },
              child: Text(strings.tr('تأكيد الكمية', 'Confirm Quantity')),
            ),
          ],
        );
      },
    );
    if (context.mounted && result != null) onChanged?.call(result);
  }
}
