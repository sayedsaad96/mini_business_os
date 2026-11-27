import 'package:material_ui/material_ui.dart';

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
  Widget build(BuildContext context) => Tooltip(
    message: 'تعديل الكمية المرتجعة',
    child: TextButton(
      onPressed: onChanged == null ? null : () => _edit(context),
      child: Text(quantity.formatArabic(unitName: unitName ?? '')),
    ),
  );

  Future<void> _edit(BuildContext context) async {
    final formKey = GlobalKey<FormState>();
    Quantity? value;
    final result = await showDialog<Quantity>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعديل الكمية المرتجعة'),
        content: Form(
          key: formKey,
          child: TextFormField(
            initialValue: quantity.toDisplayString(),
            autofocus: true,
            maxLength: 32,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'الكمية'),
            validator: (text) {
              try {
                final entered = parseQuantityInput(
                  text ?? '',
                  scale: quantity.scale,
                );
                if (!entered.isPositive) return 'أدخل كمية أكبر من الصفر';
                value = entered;
                return null;
              } on ArgumentError {
                return 'أدخل كمية صالحة بهذه الوحدة';
              }
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, value);
              }
            },
            child: const Text('تأكيد الكمية'),
          ),
        ],
      ),
    );
    if (context.mounted && result != null) onChanged?.call(result);
  }
}
