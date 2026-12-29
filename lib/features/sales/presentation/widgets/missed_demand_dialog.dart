import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../products/domain/models/product.dart';
import '../../domain/services/missed_demand.dart';

class MissedDemandDialog extends StatefulWidget {
  const MissedDemandDialog({
    super.key,
    required this.scope,
    this.product,
    this.initialName = '',
  });
  final CommercialScope scope;
  final Product? product;
  final String initialName;
  @override
  State<MissedDemandDialog> createState() => _MissedDemandDialogState();
}

class _MissedDemandDialogState extends State<MissedDemandDialog> {
  final _requestId = const Uuid().v4();
  late final TextEditingController name;
  final quantity = TextEditingController(text: '1'),
      unit = TextEditingController(),
      price = TextEditingController(),
      phone = TextEditingController();
  bool consent = false, busy = false;
  String reason = 'out_of_stock';
  String? error;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(
      text: widget.product?.name ?? widget.initialName,
    );
    unit.text = widget.product?.baseUnit.name ?? '';
  }

  @override
  void dispose() {
    name.dispose();
    quantity.dispose();
    unit.dispose();
    price.dispose();
    phone.dispose();
    super.dispose();
  }

  int? fixed(String value, int scale) {
    final text = value.trim();
    if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(text)) {
      return null;
    }
    final parts = text.split('.');
    final whole = int.tryParse(parts[0]);
    if (whole == null || whole > 1000000000) {
      return null;
    }
    final n =
        whole * 1000 +
        int.parse((parts.length > 1 ? parts[1] : '').padRight(3, '0'));
    return n * scale % 1000 == 0 ? n * scale ~/ 1000 : null;
  }

  Future<void> save() async {
    final scale = widget.product?.baseUnit.scale ?? 1000,
        q = fixed(quantity.text, widget.product?.baseUnit.scale ?? 1000);
    final p = price.text.trim().isEmpty ? null : fixed(price.text, 100);
    if (name.text.trim().isEmpty ||
        q == null ||
        q <= 0 ||
        (price.text.trim().isNotEmpty && p == null) ||
        (phone.text.trim().isNotEmpty && !consent)) {
      setState(
        () => error = context.tr(
          'تحقق من الاسم والكمية والسعر وموافقة التواصل.',
          'Check the name, quantity, price and contact consent.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await MissedDemandService(widget.scope).recordMiss(
        MissInput(
          name: name.text,
          productId: widget.product?.id,
          unitId: widget.product?.baseUnit.id,
          unitName: unit.text.trim(),
          quantity: q,
          scale: scale,
          priceMinor: p,
          reason: reason,
          phone: phone.text,
          contactConsent: consent,
        ),
        requestId: _requestId,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.tr(
            'تعذر حفظ الطلب.',
            'Could not save the request.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('طلب غير متوفر', 'Unavailable request')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            enabled: !busy && widget.product == null,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: context.tr('الصنف أو الاسم', 'Item or name'),
            ),
          ),
          TextField(
            controller: quantity,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.tr('الكمية', 'Quantity'),
            ),
          ),
          TextField(
            controller: unit,
            enabled: !busy && widget.product == null,
            decoration: InputDecoration(
              labelText: context.tr('الوحدة', 'Unit'),
            ),
          ),
          TextField(
            controller: price,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.tr(
                'سعر الوحدة (اختياري)',
                'Unit price (optional)',
              ),
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: reason,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('السبب', 'Reason'),
            ),
            items: [
              DropdownMenuItem(
                value: 'out_of_stock',
                child: Text(context.tr('نفاد', 'Out of stock')),
              ),
              DropdownMenuItem(
                value: 'price',
                child: Text(context.tr('السعر غير مناسب', 'Price unsuitable')),
              ),
              DropdownMenuItem(
                value: 'other',
                child: Text(context.tr('آخر', 'Other')),
              ),
            ],
            onChanged: busy ? null : (value) => setState(() => reason = value!),
          ),
          TextField(
            controller: phone,
            enabled: !busy,
            maxLength: 32,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: context.tr(
                'رقم للتواصل (اختياري)',
                'Contact phone (optional)',
              ),
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: consent,
            onChanged: busy
                ? null
                : (v) => setState(() => consent = v ?? false),
            title: Text(
              context.tr(
                'وافق العميل على التواصل',
                'Customer consented to contact',
              ),
            ),
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: Text(context.tr('إلغاء', 'Cancel')),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(context.tr('حفظ الطلب', 'Save request')),
      ),
    ],
  );
}
