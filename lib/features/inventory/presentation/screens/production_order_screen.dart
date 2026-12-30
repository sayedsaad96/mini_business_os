import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../domain/repositories/production_repository.dart';

class ProductionOrderScreen extends StatefulWidget {
  const ProductionOrderScreen({
    super.key,
    required this.merchantId,
    required this.branchId,
    required this.products,
    required this.repository,
  });

  final String merchantId;
  final String branchId;
  final ProductRepository products;
  final ProductionRepository repository;

  @override
  State<ProductionOrderScreen> createState() => _ProductionOrderScreenState();
}

class _MaterialLine {
  _MaterialLine(this.id);
  final int id;
  Product? product;
  final quantity = TextEditingController();
}

class _ProductionOrderScreenState extends State<ProductionOrderScreen> {
  final scroll = ScrollController();
  final outputQuantity = TextEditingController();
  final lines = <_MaterialLine>[_MaterialLine(0)];
  int nextId = 1;
  List<Product> products = [];
  Product? output;
  ProductionOrder? order;
  ProductionQuote? quote;
  String? error;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    scroll.dispose();
    outputQuantity.dispose();
    for (final line in lines) {
      line.quantity.dispose();
    }
    super.dispose();
  }

  void _showError(Object failure) {
    if (!mounted) return;
    setState(() {
      error = failure is StateError
          ? failure.message
          : context.tr(
              'تعذر إتمام العملية. راجع البيانات وحاول مرة أخرى.',
              'Could not complete the operation. Check the details and retry.',
            );
    });
    _reveal(bottom: false);
  }

  void _reveal({required bool bottom}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      scroll.animateTo(
        bottom ? scroll.position.maxScrollExtent : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final loaded = await widget.products.getProducts(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
      );
      if (!mounted) return;
      setState(
        () =>
            products = loaded.where((p) => p.isActive && p.trackStock).toList(),
      );
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _changed() => setState(() {
    order = null;
    quote = null;
    error = null;
  });

  Future<void> _preview() async {
    if (busy) return;
    ProductionOrder draft;
    try {
      final selected = output;
      if (selected == null || lines.isEmpty) throw ArgumentError();
      final amount = parseQuantityInput(
        outputQuantity.text,
        scale: selected.baseUnit.scale,
      );
      if (!amount.isPositive) throw ArgumentError();
      final materials = <String, Quantity>{};
      for (final line in lines) {
        final product = line.product;
        if (product == null ||
            product.id == selected.id ||
            materials.containsKey(product.id)) {
          throw ArgumentError();
        }
        final quantity = parseQuantityInput(
          line.quantity.text,
          scale: product.baseUnit.scale,
        );
        if (!quantity.isPositive) throw ArgumentError();
        materials[product.id] = quantity;
      }
      draft = ProductionOrder(
        id: order?.id ?? const Uuid().v4(),
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        outputProductId: selected.id,
        outputQuantity: amount,
        materials: materials,
      );
    } catch (_) {
      setState(
        () => error = context.tr(
          'اختر المنتج والخامات المختلفة وأدخل كميات موجبة صحيحة حسب دقة الوحدة',
          'Select distinct products and enter positive quantities matching unit precision',
        ),
      );
      _reveal(bottom: false);
      return;
    }
    setState(() {
      busy = true;
      error = null;
      quote = null;
    });
    try {
      final result = await widget.repository.preview(draft);
      if (mounted) {
        setState(() {
          order = draft;
          quote = result;
        });
        _reveal(bottom: true);
      }
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirm() async {
    final draft = order;
    final reviewed = quote;
    if (busy || draft == null || reviewed == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          context.tr('تأكيد أمر الإنتاج؟', 'Confirm production order?'),
        ),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('سيُخصم من المخزون', 'Issue from stock')),
            for (final line in lines)
              Text(
                '${line.product!.name} · ${line.quantity.text} ${line.product!.baseUnit.symbol}',
              ),
            const SizedBox(height: 12),
            Text(context.tr('سيُضاف للمخزون', 'Receive into stock')),
            Text(
              '${output!.name} · ${outputQuantity.text} ${output!.baseUnit.symbol}',
            ),
            const SizedBox(height: 12),
            Text(
              '${context.tr("تكلفة الخامات", "Material cost")} · ${reviewed.totalCost.formatted}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('رجوع', 'Back')),
          ),
          FilledButton(
            key: const ValueKey('production-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.l10n.confirm),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        busy ||
        order != draft ||
        quote != reviewed) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.repository.complete(draft, reviewed);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _productField({
    required Key key,
    required String label,
    required Product? value,
    required ValueChanged<Product?> onChanged,
  }) => DropdownButtonFormField<Product>(
    key: key,
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final product in products)
        DropdownMenuItem(
          value: product,
          child: Text(product.name, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: busy ? null : onChanged,
  );

  Widget _quantityField({
    required Key key,
    required TextEditingController controller,
    required Product? product,
  }) => TextField(
    key: key,
    controller: controller,
    enabled: !busy,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: context.tr('الكمية', 'Quantity'),
      suffix: product == null ? null : Text(product.baseUnit.symbol),
    ),
    onChanged: (_) => _changed(),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('أمر إنتاج', 'Production order'))),
    body: PageContainer(
      maxWidth: 760,
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            MaterialBanner(
              content: Text(error!),
              actions: [
                if (products.isEmpty)
                  TextButton(
                    onPressed: busy ? null : _load,
                    child: Text(context.l10n.retry),
                  ),
                TextButton(
                  onPressed: busy ? null : () => setState(() => error = null),
                  child: Text(context.l10n.close),
                ),
              ],
            ),
          if (!busy && products.length < 2 && error == null)
            Text(
              context.tr(
                'أضف منتجًا نهائيًا وخامة واحدة على الأقل في الأصناف، وفعّل تتبع المخزون لهما.',
                'Add a finished product and at least one material with stock tracking enabled.',
              ),
            ),
          const SizedBox(height: 16),
          _productField(
            key: const ValueKey('production-output-product'),
            label: context.tr('المنتج النهائي', 'Finished product'),
            value: output,
            onChanged: (value) {
              output = value;
              _changed();
            },
          ),
          const SizedBox(height: 12),
          _quantityField(
            key: const ValueKey('production-output-quantity'),
            controller: outputQuantity,
            product: output,
          ),
          const SizedBox(height: 24),
          Text(
            context.tr('الخامات المستهلكة', 'Materials consumed'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final line in lines)
            Padding(
              key: ValueKey(line.id),
              padding: const EdgeInsets.only(top: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      _productField(
                        key: ValueKey('production-material-product-${line.id}'),
                        label: context.tr('الخامة', 'Material'),
                        value: line.product,
                        onChanged: (value) {
                          line.product = value;
                          _changed();
                        },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _quantityField(
                              key: ValueKey(
                                'production-material-quantity-${line.id}',
                              ),
                              controller: line.quantity,
                              product: line.product,
                            ),
                          ),
                          IconButton(
                            key: ValueKey(
                              'production-remove-material-${line.id}',
                            ),
                            tooltip: context.tr(
                              'حذف الخامة',
                              'Remove material',
                            ),
                            onPressed: busy || lines.length == 1
                                ? null
                                : () {
                                    setState(() {
                                      lines.remove(line);
                                      order = null;
                                      quote = null;
                                    });
                                    line.quantity.dispose();
                                  },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('production-add-material'),
            onPressed: busy
                ? null
                : () => setState(() {
                    lines.add(_MaterialLine(nextId++));
                    order = null;
                    quote = null;
                  }),
            icon: const Icon(Icons.add),
            label: Text(context.tr('إضافة خامة', 'Add material')),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('production-preview'),
            onPressed: busy || products.length < 2 ? null : _preview,
            child: Text(context.tr('معاينة التكلفة', 'Preview cost')),
          ),
          if (quote != null) ...[
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${context.tr('إجمالي تكلفة الخامات', 'Total material cost')}: ${quote!.totalCost.formatted}',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${context.tr('تكلفة الوحدة', 'Unit cost')}: ${quote!.unitCost.formatted}',
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('production-post'),
                      onPressed: busy ? null : _confirm,
                      child: Text(
                        context.tr(
                          'ترحيل أمر الإنتاج',
                          'Post production order',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
