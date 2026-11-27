import 'package:material_ui/material_ui.dart';

import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../auth/presentation/widgets/active_staff_badge.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../domain/repositories/stock_count_repository.dart';

class StockCountScreen extends StatefulWidget {
  const StockCountScreen({
    super.key,
    required this.branchId,
    required this.repository,
    required this.products,
    this.merchantId,
  });
  final String branchId;
  final String? merchantId;
  final StockCountRepository repository;
  final ProductRepository products;
  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  List<StockCount> counts = [];
  List<Product> products = [];
  StockCount? current;
  final selected = <String>{};
  final controllers = <String, TextEditingController>{};
  bool busy = true, blind = false, creating = false;
  String scope = 'all';
  String? category, error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) {
      setState(() {
        busy = false;
      });
    }
  }

  Future<void> _load() => _run(() async {
    final loaded = await Future.wait([
      widget.repository.listCounts(widget.branchId),
      widget.products.getProducts(merchantId: widget.merchantId, branchId: widget.branchId),
    ]);
    counts = loaded[0] as List<StockCount>;
    products = (loaded[1] as List<Product>)
        .where((p) => p.isActive && p.trackStock)
        .toList();
  });
  void _open(StockCount count) {
    for (final item in count.items) {
      final controller = controllers.putIfAbsent(
        item.productId,
        () => TextEditingController(),
      );
      controller.text = item.countedQuantity?.toDisplayString() ?? '';
    }
    setState(() {
      current = count;
      creating = false;
      error = null;
    });
  }

  Future<void> _start() async {
    final ids = switch (scope) {
      'category' =>
        products
            .where((p) => p.categoryId == category)
            .map((p) => p.id)
            .toSet(),
      'selected' => selected,
      _ => products.map((p) => p.id).toSet(),
    };
    if (ids.isEmpty) {
      setState(() => error = 'اختر صنفاً واحداً على الأقل');
      return;
    }
    await _run(() async {
      final count = await widget.repository.start(
        branchId: widget.branchId,
        productIds: ids,
        blind: blind,
      );
      if (mounted) _open(count);
    });
  }

  Future<void> _submit() async {
    final values = <String, Quantity>{};
    try {
      for (final item in current!.items) {
        final value = parseQuantityInput(
          controllers[item.productId]!.text,
          scale: item.snapshotQuantity.scale,
        );
        if (value.isNegative) throw ArgumentError();
        values[item.productId] = value;
      }
    } catch (_) {
      setState(
        () => error = 'أدخل كمية صحيحة غير سالبة لكل صنف وبدقة تناسب وحدته',
      );
      return;
    }
    await _run(() async {
      final count = await widget.repository.submit(
        countId: current!.id,
        quantities: values,
      );
      if (mounted) _open(count);
    });
  }

  Future<void> _finish(bool post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(post ? 'ترحيل الجرد؟' : 'إلغاء الجرد؟'),
        content: Text(
          post
              ? 'سيتم تطبيق فروق الجرد على المخزون.'
              : 'سيتم إلغاء جلسة الجرد.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final count = post
          ? await widget.repository.post(current!.id)
          : await widget.repository.cancel(current!.id);
      if (mounted) _open(count);
    });
  }

  String _difference(Quantity counted, Quantity snapshot) {
    final scale =
        BigInt.from(counted.scale) *
        BigInt.from(snapshot.scale) ~/
        BigInt.from(counted.scale).gcd(BigInt.from(snapshot.scale));
    final raw =
        BigInt.from(counted.rawValue) * (scale ~/ BigInt.from(counted.scale)) -
        BigInt.from(snapshot.rawValue) * (scale ~/ BigInt.from(snapshot.scale));
    final limit = BigInt.one << 63;
    if (raw < -limit || raw >= limit || scale >= limit) {
      return 'الفرق أكبر من الحد المدعوم';
    }
    return Quantity(raw.toInt(), scale: scale.toInt()).toDisplayString();
  }

  String _status(StockCountStatus status) => switch (status) {
    StockCountStatus.counting => 'قيد العد',
    StockCountStatus.review => 'بانتظار المراجعة',
    StockCountStatus.posted => 'مرحل',
    StockCountStatus.cancelled => 'ملغى',
  };
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('جرد المخزون'),
        actions: [
          if (widget.merchantId != null)
            Center(
              child: ActiveStaffBadge(
                merchantId: widget.merchantId!,
                branchId: widget.branchId,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            MaterialBanner(
              content: Text('$error'),
              leading: const Icon(Icons.error_outline, color: Colors.red),
              actions: [
                TextButton(
                  onPressed: busy ? null : _load,
                  child: const Text('إعادة المحاولة'),
                ),
                TextButton(
                  onPressed: () => setState(() => error = null),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          Expanded(
            child: busy && counts.isEmpty && current == null && !creating
                ? const Center(child: CircularProgressIndicator())
                : current != null
                ? _countView()
                : creating
                ? _createView()
                : _listView(),
          ),
        ],
      ),
    ),
  );
  Widget _listView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      FilledButton.icon(
        onPressed: busy
            ? null
            : () => setState(() {
                creating = true;
                error = null;
              }),
        icon: const Icon(Icons.add),
        label: const Text('بدء جرد جديد'),
      ),
      if (counts.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('لا توجد جلسات جرد')),
        ),
      for (final count in counts)
        Card(
          child: ListTile(
            title: Text(_status(count.status)),
            subtitle: Text(
              '${count.createdAt.toLocal()} · ${count.items.length} صنف',
            ),
            trailing: const Icon(Icons.chevron_left),
            onTap: busy ? null : () => _open(count),
          ),
        ),
    ],
  );
  Widget _createView() {
    final categories = <String, String>{};
    for (final p in products) {
      if (p.categoryId != null) {
        categories[p.categoryId!] = p.categoryName ?? p.categoryId!;
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'اختر نطاق الجرد',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        RadioGroup<String>(
          groupValue: scope,
          onChanged: (value) => setState(() => scope = value!),
          child: const Column(
            children: [
              RadioListTile(value: 'all', title: Text('كل الأصناف')),
              RadioListTile(value: 'category', title: Text('تصنيف محدد')),
              RadioListTile(value: 'selected', title: Text('أصناف محددة')),
            ],
          ),
        ),
        if (scope == 'category')
          DropdownButtonFormField<String>(
            initialValue: category,
            decoration: const InputDecoration(labelText: 'التصنيف'),
            items: categories.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (value) => setState(() => category = value),
          ),
        if (scope == 'selected')
          for (final p in products)
            CheckboxListTile(
              value: selected.contains(p.id),
              title: Text(p.name),
              onChanged: (value) => setState(() {
                if (value == true) {
                  selected.add(p.id);
                } else {
                  selected.remove(p.id);
                }
              }),
            ),
        SwitchListTile(
          value: blind,
          onChanged: (value) => setState(() => blind = value),
          title: const Text('جرد أعمى'),
          subtitle: const Text('إخفاء الرصيد الدفتري أثناء العد'),
        ),
        FilledButton(
          onPressed: busy ? null : _start,
          child: const Text('بدء العد'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  creating = false;
                  error = null;
                }),
          child: const Text('رجوع'),
        ),
      ],
    );
  }

  Widget _countView() {
    final count = current!;
    final counting = count.status == StockCountStatus.counting;
    final review = count.status == StockCountStatus.review;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _status(count.status),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final item in count.items)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.productName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (!count.blind || !counting)
                    Text(
                      'الرصيد الدفتري: ${item.snapshotQuantity.toDisplayString()}',
                    ),
                  if (counting)
                    TextField(
                      controller: controllers[item.productId],
                      enabled: !busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'الكمية الفعلية',
                      ),
                    ),
                  if (!counting && item.countedQuantity != null) ...[
                    Text(
                      'الكمية الفعلية: ${item.countedQuantity!.toDisplayString()}',
                    ),
                    Text(
                      'الفرق: ${_difference(item.countedQuantity!, item.snapshotQuantity)}',
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (counting)
          FilledButton(
            onPressed: busy ? null : _submit,
            child: const Text('إرسال للمراجعة'),
          ),
        if (review)
          FilledButton(
            onPressed: busy ? null : () => _finish(true),
            child: const Text('ترحيل الجرد'),
          ),
        if (counting || review)
          TextButton(
            onPressed: busy ? null : () => _finish(false),
            child: const Text('إلغاء الجرد'),
          ),
        TextButton(
          onPressed: busy
              ? null
              : () {
                  setState(() {
                    current = null;
                    error = null;
                  });
                  _load();
                },
          child: const Text('العودة للجلسات'),
        ),
      ],
    );
  }
}
