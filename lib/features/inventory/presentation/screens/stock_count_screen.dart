import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/status_pill.dart';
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
      setState(
        () => error = context.tr(
          'اختر صنفاً واحداً على الأقل',
          'Select at least one product',
        ),
      );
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
        () => error = context.tr(
          'أدخل كمية صحيحة غير سالبة لكل صنف وبدقة تناسب وحدته',
          'Enter a valid non-negative quantity matching each unit precision',
        ),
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
        title: Text(
          post
              ? context.tr('ترحيل الجرد؟', 'Post stock count?')
              : context.tr('إلغاء الجرد؟', 'Cancel stock count?'),
        ),
        content: Text(
          post
              ? context.tr(
                  'سيتم تطبيق فروق الجرد على المخزون.',
                  'Count variances will be applied to inventory.',
                )
              : context.tr(
                  'سيتم إلغاء جلسة الجرد.',
                  'The stock count session will be cancelled.',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.tr('رجوع', 'Back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l10n.confirm),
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
      return context.tr(
        'الفرق أكبر من الحد المدعوم',
        'Variance exceeds supported limit',
      );
    }
    return Quantity(raw.toInt(), scale: scale.toInt()).toDisplayString();
  }

  String _status(BuildContext context, StockCountStatus status) => switch (status) {
    StockCountStatus.counting => context.tr('قيد العد', 'Counting'),
    StockCountStatus.review => context.tr('بانتظار المراجعة', 'Pending Review'),
    StockCountStatus.posted => context.tr('مرحل', 'Posted'),
    StockCountStatus.cancelled => context.tr('ملغى', 'Cancelled'),
  };

  AppTone _statusTone(StockCountStatus status) => switch (status) {
    StockCountStatus.counting => AppTone.info,
    StockCountStatus.review => AppTone.warning,
    StockCountStatus.posted => AppTone.success,
    StockCountStatus.cancelled => AppTone.danger,
  };

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.audit,
          title: context.tr('جرد المخزون', 'Stock Count'),
          tone: AppTone.info,
        ),
        actions: [
          if (widget.merchantId != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Center(
                child: ActiveStaffBadge(
                  merchantId: widget.merchantId!,
                  branchId: widget.branchId,
                ),
              ),
            ),
        ],
      ),
      body: PageContainer(
        maxWidth: 960,
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              MaterialBanner(
                content: Text('$error'),
                leading: Icon(AppIcons.error, color: semantic.danger),
                actions: [
                  TextButton(
                    onPressed: busy ? null : _load,
                    child: Text(context.l10n.retry),
                  ),
                  TextButton(
                    onPressed: () => setState(() => error = null),
                    child: Text(context.l10n.close),
                  ),
                ],
              ),
            Expanded(
              child: busy && counts.isEmpty && current == null && !creating
                  ? const LoadingView(items: 6)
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
  }
  Widget _listView() {
    final semantic = AppSemanticColors.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: busy
              ? null
              : () => setState(() {
                  creating = true;
                  error = null;
                }),
          icon: const Icon(AppIcons.add),
          label: Text(context.tr('بدء جرد جديد', 'Start New Count')),
        ),
        if (counts.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                context.tr('لا توجد جلسات جرد', 'No stock count sessions'),
                style: TextStyle(color: semantic.textSecondary),
              ),
            ),
          ),
        for (final count in counts)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: busy ? null : () => _open(count),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StatusPill(
                          label: _status(context, count.status),
                          tone: _statusTone(count.status),
                          showDot: true,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${context.l10n.formatDateTime(count.createdAt.toLocal())} · ${context.tr('${count.items.length} صنف', '${count.items.length} items')}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontFeatures: AppTypography.tabularFigures,
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(AppIcons.chevronForward, size: 16, color: semantic.textFaint),
                ],
              ),
            ),
          ),
      ],
    );
  }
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
        Text(
          context.tr('اختر نطاق الجرد', 'Choose Count Scope'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        RadioGroup<String>(
          groupValue: scope,
          onChanged: (value) => setState(() => scope = value!),
          child: Column(
            children: [
              RadioListTile(
                value: 'all',
                title: Text(context.tr('كل الأصناف', 'All Products')),
              ),
              RadioListTile(
                value: 'category',
                title: Text(context.tr('تصنيف محدد', 'Specific Category')),
              ),
              RadioListTile(
                value: 'selected',
                title: Text(context.tr('أصناف محددة', 'Selected Products')),
              ),
            ],
          ),
        ),
        if (scope == 'category')
          DropdownButtonFormField<String>(
            initialValue: category,
            decoration: InputDecoration(
              labelText: context.tr('التصنيف', 'Category'),
            ),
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
          title: Text(context.tr('جرد أعمى', 'Blind Count')),
          subtitle: Text(
            context.tr(
              'إخفاء الرصيد الدفتري أثناء العد',
              'Hide book balances while counting',
            ),
          ),
        ),
        FilledButton(
          onPressed: busy ? null : _start,
          child: Text(context.tr('بدء العد', 'Start Counting')),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  creating = false;
                  error = null;
                }),
          child: Text(context.tr('رجوع', 'Back')),
        ),
      ],
    );
  }

  Widget _countView() {
    final count = current!;
    final counting = count.status == StockCountStatus.counting;
    final review = count.status == StockCountStatus.review;
    final semantic = AppSemanticColors.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: StatusPill(
            label: _status(context, count.status),
            tone: _statusTone(count.status),
          ),
        ),
        for (final item in count.items)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.productName,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: semantic.textPrimary,
                    ),
                  ),
                  if (!count.blind || !counting)
                    Text(
                      context.tr(
                        'الرصيد الدفتري: ${item.snapshotQuantity.toDisplayString()}',
                        'Book balance: ${item.snapshotQuantity.toDisplayString()}',
                      ),
                      style: TextStyle(
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.textSecondary,
                      ),
                    ),
                  if (counting) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: controllers[item.productId],
                      enabled: !busy,
                      style: const TextStyle(
                        fontFeatures: AppTypography.tabularFigures,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'الكمية الفعلية',
                          'Actual Quantity',
                        ),
                      ),
                    ),
                  ],
                  if (!counting && item.countedQuantity != null) ...[
                    Text(
                      context.tr(
                        'الكمية الفعلية: ${item.countedQuantity!.toDisplayString()}',
                        'Actual quantity: ${item.countedQuantity!.toDisplayString()}',
                      ),
                      style: const TextStyle(
                        fontFeatures: AppTypography.tabularFigures,
                      ),
                    ),
                    Text(
                      context.tr(
                        'الفرق: ${_difference(item.countedQuantity!, item.snapshotQuantity)}',
                        'Variance: ${_difference(item.countedQuantity!, item.snapshotQuantity)}',
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTypography.tabularFigures,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (counting)
          FilledButton.icon(
            onPressed: busy ? null : _submit,
            icon: const Icon(AppIcons.send),
            label: Text(context.tr('إرسال للمراجعة', 'Submit for Review')),
          ),
        if (review)
          FilledButton.icon(
            onPressed: busy ? null : () => _finish(true),
            icon: const Icon(AppIcons.success),
            label: Text(context.tr('ترحيل الجرد', 'Post Count')),
          ),
        if (counting || review)
          TextButton.icon(
            onPressed: busy ? null : () => _finish(false),
            icon: Icon(AppIcons.close, size: 18, color: semantic.danger),
            label: Text(
              context.tr('إلغاء الجرد', 'Cancel Count'),
              style: TextStyle(color: semantic.danger),
            ),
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
          child: Text(context.tr('العودة للجلسات', 'Back to Sessions')),
        ),
      ],
    );
  }
}
