import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/slow_stock.dart';

class SlowStockScreen extends StatefulWidget {
  const SlowStockScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<SlowStockScreen> createState() => _SlowStockScreenState();
}

class _SlowStockScreenState extends State<SlowStockScreen> {
  late final service = SlowStockService(widget.scope);
  List<SlowItem> items = [];
  List<Map<String, dynamic>> actions = [];
  Set<String> paused = {};
  int? linkedSales, linkedCash;
  bool busy = true;
  String? message;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (mounted) {
      setState(() {
        busy = true;
        message = null;
      });
    }
    try {
      final now = DateTime.now();
      final results = await service.rank(asOf: now);
      final records = await service.actions();
      final holds = await service.pausedProducts(now);
      int? sales, cash;
      try {
        final linked = await service.lastThirtyDays(asOf: now);
        sales = linked.uniqueSalesMinor;
        cash = linked.collectionsMinor;
      } on StateError {
        // The inventory remains available without report access.
      }
      if (mounted) {
        setState(() {
          items = results;
          actions = records;
          paused = holds;
          linkedSales = sales;
          linkedCash = cash;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = context.tr(
            'تعذر تحميل المخزون. راجع الصلاحية وحاول مرة أخرى.',
            'Unable to load stock. Check access and try again.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> run(Future<void> Function() task) async {
    try {
      await task();
      await load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تعذر تنفيذ الإجراء. راجع الصلاحية والرصيد.',
                'Unable to complete the action. Check access and stock.',
              ),
            ),
          ),
        );
      }
    }
  }

  String quantity(int raw) {
    final whole = raw ~/ 1000000,
        fraction = (raw % 1000000)
            .toString()
            .padLeft(6, '0')
            .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? '$whole' : '$whole.$fraction';
  }

  String date(DateTime? value) => value == null
      ? context.tr('غير معروف', 'Unknown')
      : value.toLocal().toIso8601String().substring(0, 10);
  String money(int? value) => value == null
      ? context.tr('غير معروف', 'Unknown')
      : context.formatMoney(Money(value));

  Future<void> editPause(SlowItem item) async {
    final controller = TextEditingController(text: '30');
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.tr('تعليق اقتراح إعادة الشراء', 'Pause purchase suggestions'),
        ),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: context.tr('عدد الأيام', 'Days'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, int.tryParse(controller.text)),
            child: Text(context.tr('حفظ', 'Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) {
      return;
    }
    if (result <= 0 || result > 3650) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'أدخل عدد أيام من 1 إلى 3650.',
                'Enter 1 to 3650 days.',
              ),
            ),
          ),
        );
      }
      return;
    }
    await run(
      () => service.pausePurchasing(
        item.productId,
        until: DateTime.now().toUtc().add(Duration(days: result)),
      ),
    );
  }

  Future<void> simulate(SlowItem item) async {
    final controller = TextEditingController(text: '10');
    final raw = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('محاكاة خصم', 'Discount simulation')),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: context.tr('نسبة الخصم %', 'Discount %'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.tr('معاينة', 'Preview')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null) {
      return;
    }
    try {
      final bps = parseQuantityInput(raw, scale: 100).rawValue;
      final result = await service.simulateDiscount(item.productId, bps);
      if (!mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(item.name),
          content: Text(
            context.tr(
              'السعر بعد الخصم: ${money(result.grossMinor)}\nالسعر الصافي: ${money(result.netMinor)}\nأدنى سعر: ${money(result.floorMinor)}\nفرق تكلفة التعويض: ${money(result.replacementGapMinor)}\n${result.violatesFloor ? 'أقل من الحد الأدنى، راجع المسؤول.' : ''}',
              'Price after discount: ${money(result.grossMinor)}\nNet price: ${money(result.netMinor)}\nMinimum price: ${money(result.floorMinor)}\nReplacement gap: ${money(result.replacementGapMinor)}\n${result.violatesFloor ? 'Below minimum, review required.' : ''}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('إغلاق', 'Close')),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تعذرت المحاكاة. تحقق من النسبة والصلاحية.',
                'Simulation failed. Check the rate and access.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> createAction(SlowItem item) async {
    final quantityController = TextEditingController(
      text: quantity(item.baseQuantity),
    );
    final daysController = TextEditingController(text: '30');
    var kind = 'discount';
    var requestingBranch = '';
    String? validation;
    final result = await showDialog<(String, int, int)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            context.tr('تسجيل خطة للمتابعة', 'Record follow-up plan'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(
                      value: 'discount',
                      child: Text(context.tr('مراجعة خصم', 'Review discount')),
                    ),
                    DropdownMenuItem(
                      value: 'bundle',
                      child: Text(
                        context.tr('مراجعة عرض مجمع', 'Review bundle'),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'supplier_return',
                      child: Text(
                        context.tr(
                          'مراجعة إرجاع للمورد',
                          'Review supplier return',
                        ),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'transfer_review',
                      child: Text(
                        context.tr(
                          'مراجعة نقل لفرع آخر',
                          'Review branch transfer',
                        ),
                      ),
                    ),
                  ],
                  onChanged: (v) => update(() {
                    kind = v ?? kind;
                    validation = null;
                  }),
                ),
                if (kind == 'transfer_review') ...[
                  TextFormField(
                    initialValue: requestingBranch,
                    maxLength: 80,
                    onChanged: (value) => requestingBranch = value.trim(),
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'اسم الفرع صاحب الطلب',
                        'Requesting branch name',
                      ),
                    ),
                  ),
                  Text(
                    context.tr(
                      'أدخل الكمية التي طلبها الفرع. الاقتراح يقتصر على الرصيد الموجود ولا ينفّذ النقل.',
                      'Enter the requested quantity. The suggestion is limited to available stock and does not move it.',
                    ),
                  ),
                ],
                TextField(
                  controller: quantityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'الكمية المستهدفة بوحدة الصنف',
                      'Target quantity in base units',
                    ),
                  ),
                ),
                TextField(
                  controller: daysController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'المراجعة بعد أيام',
                      'Review after days',
                    ),
                  ),
                ),
                if (validation != null)
                  Text(
                    validation!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final target = parseQuantityInput(
                    quantityController.text,
                    scale: 1000000,
                  ).rawValue;
                  final days = int.parse(daysController.text);
                  if (target <= 0 ||
                      days <= 0 ||
                      days > 3650 ||
                      (kind == 'transfer_review'
                          ? requestingBranch.isEmpty
                          : target > item.baseQuantity)) {
                    throw const FormatException();
                  }
                  Navigator.pop(context, (
                    kind,
                    target > item.baseQuantity ? item.baseQuantity : target,
                    days,
                  ));
                } on FormatException {
                  update(
                    () => validation = context.tr(
                      'راجع الفرع والكمية والمهلة من يوم إلى 3650 يومًا.',
                      'Check branch, quantity and review period (1–3650 days).',
                    ),
                  );
                } on ArgumentError {
                  update(
                    () => validation = context.tr(
                      'تحقّق من الكمية.',
                      'Check the quantity.',
                    ),
                  );
                }
              },
              child: Text(context.tr('حفظ الخطة', 'Save plan')),
            ),
          ],
        ),
      ),
    );
    quantityController.dispose();
    daysController.dispose();
    if (result == null) {
      return;
    }
    await run(() async {
      await service.createAction(
        item.productId,
        kind: result.$1,
        requestingBranch: requestingBranch,
        targetBase: result.$2,
        reviewAt: DateTime.now().toUtc().add(Duration(days: result.$3)),
      );
    });
  }

  Future<void> linkSale(Map<String, dynamic> action) async {
    try {
      final lines = await service.saleOptions(action['id'] as String);
      if (!mounted) {
        return;
      }
      if (lines.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'لا توجد بنود بيع لاحقة لهذه الخطة.',
                'No later sale lines found for this plan.',
              ),
            ),
          ),
        );
        return;
      }
      final line = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(context.tr('اختر بند البيع', 'Choose sale line')),
          children: [
            for (final l in lines)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, l),
                child: Text(
                  '${l['invoice_number']} · ${l['quantity_value']}/${l['quantity_scale']} × ${l['base_unit_multiplier']}',
                ),
              ),
          ],
        ),
      );
      if (line == null || !mounted) {
        return;
      }
      final controller = TextEditingController();
      final raw = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            context.tr('الكمية بوحدة الصنف الأساسية', 'Quantity in base units'),
          ),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: Text(context.tr('ربط', 'Link')),
            ),
          ],
        ),
      );
      controller.dispose();
      if (raw == null) {
        return;
      }
      final amount = parseQuantityInput(raw, scale: 1000000).rawValue;
      await run(
        () => service.linkSale(
          action['id'] as String,
          line['id'] as String,
          baseQuantity: amount,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('تعذر ربط البيع.', 'Could not link sale.'),
            ),
          ),
        );
      }
    }
  }

  Widget itemCard(SlowItem item) {
    final isPaused = paused.contains(item.productId);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name, style: Theme.of(context).textTheme.titleMedium),
            Text(
              context.tr(
                'الكمية ${quantity(item.baseQuantity)} · تكلفة الرصيد ${money(item.exposureMinor)}${item.estimated ? ' (تقديري)' : ''}',
                'Quantity ${quantity(item.baseQuantity)} · Inventory cost ${money(item.exposureMinor)}${item.estimated ? ' (estimated)' : ''}',
              ),
            ),
            Text(
              context.tr(
                'آخر بيع ${date(item.lastSale)} · أول توريد ${date(item.firstSupply)} · آخر توريد ${date(item.lastSupply)}',
                'Last sale ${date(item.lastSale)} · First supply ${date(item.firstSupply)} · Latest supply ${date(item.lastSupply)}',
              ),
            ),
            Text(
              item.days == null
                  ? context.tr('العمر غير معروف', 'Age unknown')
                  : context.tr(
                      'أيام دون بيع ${item.days} · ${item.bucket ?? 'غير راكد'}',
                      'Days without sale ${item.days} · ${item.bucket ?? 'Not slow'}',
                    ),
            ),
            if (item.seasonal)
              Text(
                context.tr(
                  'موسمي، مستبعد من الركود',
                  'Seasonal, excluded from aging totals',
                ),
              ),
            if (isPaused)
              Text(
                context.tr(
                  'اقتراح إعادة الشراء معلق مؤقتًا',
                  'Purchase suggestion temporarily paused',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(
                          () => service.setSeasonal(
                            item.productId,
                            !item.seasonal,
                          ),
                        ),
                  child: Text(
                    item.seasonal
                        ? context.tr('إلغاء الموسمي', 'Clear seasonal')
                        : context.tr('صنف موسمي', 'Mark seasonal'),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => isPaused
                            ? run(() => service.clearPause(item.productId))
                            : editPause(item),
                  child: Text(
                    isPaused
                        ? context.tr('إلغاء تعليق الشراء', 'Resume suggestions')
                        : context.tr(
                            'تعليق اقتراح الشراء',
                            'Pause suggestions',
                          ),
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : () => simulate(item),
                  child: Text(context.tr('محاكاة خصم', 'Simulate discount')),
                ),
                TextButton(
                  onPressed: busy ? null : () => createAction(item),
                  child: Text(context.tr('خطة متابعة', 'Follow-up plan')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slow = items.where((i) => i.isSlow).toList();
    final total = slow.fold<int>(0, (s, i) => s + (i.exposureMinor ?? 0));
    final allKnown = items.fold<int>(0, (s, i) => s + (i.exposureMinor ?? 0));
    final percentage = allKnown == 0
        ? null
        : (BigInt.from(total) * BigInt.from(10000) ~/ BigInt.from(allKnown))
              .toInt();
    final unknown = slow.where((i) => i.exposureMinor == null).length;
    final unknownDates = items.where((i) => i.days == null).toList();
    final other = items.where((i) => !i.isSlow && i.days != null).toList();
    final names = {for (final i in items) i.productId: i.name};
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('البضاعة الراكدة', 'Slow-moving stock')),
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : message != null
          ? Center(child: Text(message!))
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    context.tr(
                      'تكلفة الرصيد الراكد المعروف ${money(total)} · أصناف بتكلفة غير معروفة $unknown',
                      'Known slow-stock cost ${money(total)} · Items with unknown cost $unknown',
                    ),
                  ),
                  if (percentage != null)
                    Text(
                      context.tr(
                        'نسبة الركود من تكلفة المخزون المعروفة ${percentage ~/ 100}.${(percentage % 100).toString().padLeft(2, '0')}%',
                        'Slow stock as a share of known inventory cost ${percentage ~/ 100}.${(percentage % 100).toString().padLeft(2, '0')}%',
                      ),
                    ),
                  if (linkedSales != null) ...[
                    Text(
                      context.tr(
                        'آخر 30 يومًا بعد المرتجعات',
                        'Last 30 days after returns',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      context.tr(
                        'مبيعات الكميات المرتبطة بالخطط  ·  ${money(linkedSales)}',
                        'Sales of linked quantities  ·  ${money(linkedSales)}',
                      ),
                    ),
                    Text(
                      context.tr(
                        'صافي تحصيل كامل فواتيرها خلال الفترة  ·  ${money(linkedCash)}',
                        'Net collected on their full invoices during this period  ·  ${money(linkedCash)}',
                      ),
                    ),
                  ],
                  Text(
                    context.tr(
                      'تاريخ آخر توريد لا يعني أن كل الرصيد قديم. النقل للمراجعة ولا يغيّر المخزون.',
                      'Latest supply does not mean every unit is old. A transfer recommendation does not move stock.',
                    ),
                  ),
                  if (slow.isEmpty)
                    Text(context.tr('لا توجد أصناف راكدة.', 'No slow stock.')),
                  for (final i in slow) itemCard(i),
                  if (unknownDates.isNotEmpty)
                    ExpansionTile(
                      title: Text(context.tr('تاريخ غير معروف', 'Unknown age')),
                      children: [for (final i in unknownDates) itemCard(i)],
                    ),
                  if (other.isNotEmpty)
                    ExpansionTile(
                      title: Text(
                        context.tr('الحديث والموسمي', 'Recent and seasonal'),
                      ),
                      children: [for (final i in other) itemCard(i)],
                    ),
                  if (actions.isNotEmpty)
                    ExpansionTile(
                      title: Text(
                        context.tr('خطط المتابعة', 'Follow-up plans'),
                      ),
                      children: [
                        for (final a in actions.reversed)
                          ListTile(
                            title: Text(
                              [
                                names[a['product_id']] ?? '${a['product_id']}',
                                if (a['requested_by_branch'] != null)
                                  context.tr(
                                    "اقتراح نقل إلى ${a['requested_by_branch']}",
                                    "Suggested transfer to ${a['requested_by_branch']}",
                                  ),
                              ].join(' · '),
                            ),
                            subtitle: Text(
                              context.tr(
                                'النوع ${a['kind']} · رصيد البداية ${quantity(a['opening_base'] as int)} · المستهدف ${quantity(a['target_base'] as int)} · المراجعة ${a['review_at']}',
                                'Type ${a['kind']} · Opening ${quantity(a['opening_base'] as int)} · Target ${quantity(a['target_base'] as int)} · Review ${a['review_at']}',
                              ),
                            ),
                            trailing: TextButton(
                              onPressed: busy ? null : () => linkSale(a),
                              child: Text(context.tr('ربط بيع', 'Link sale')),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
    );
  }
}
