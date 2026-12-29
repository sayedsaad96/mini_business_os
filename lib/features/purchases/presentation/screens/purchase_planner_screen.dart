import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/money/money.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/purchase_planner.dart';

class PurchasePlannerScreen extends StatefulWidget {
  const PurchasePlannerScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<PurchasePlannerScreen> createState() => _PlannerState();
}

class _PlannerState extends State<PurchasePlannerScreen> {
  late final service = PurchasePlanner(widget.scope);
  final fields = List.generate(3, (_) => TextEditingController(text: '0'));
  final rules = <String, OrderRules>{};
  PurchaseBasket? basket;
  List<Map<String, dynamic>> drafts = [];
  String? message;
  bool busy = false;
  String tr(String ar, String en) => context.tr(ar, en);
  String money(int value) =>
      context.formatMoney(Money(value), includeCurrency: false);
  @override
  void initState() {
    super.initState();
    _run(_calculate);
  }

  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await operation();
      drafts = await service.drafts();
    } catch (_) {
      if (mounted) {
        message = tr(
          'تعذرت العملية. راجع المبالغ والصلاحيات وأعد الحساب بأحدث الأسعار والأرصدة.',
          'Check amounts and access, then recalculate with current quotes and stock.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> _calculate() async {
    basket = null;
    final values = fields.map((f) {
      final parts = RegExp(r'^([0-9]{1,13})(?:[.,]([0-9]{1,2}))?$')
          .firstMatch(f.text.trim());
      if (parts == null) {
        throw const FormatException();
      }
      return int.parse(parts.group(1)!) * 100 +
          int.parse((parts.group(2) ?? '').padRight(2, '0'));
    }).toList();
    basket = await service.calculate(
      PlanBudget(values[0], reserve: values[1], obligations: values[2]),
      rules,
    );
  }

  Future<void> _edit(PlanLine line) async {
    final result = await showDialog<OrderRules>(
      context: context,
      builder: (_) => _OrderEditor(line, basket!.suppliers),
    );
    if (!mounted || result == null) {
      return;
    }
    rules[line.id] = result;
    await _run(_calculate);
  }

  Widget _line(PlanLine line) {
    final q = line.quote;
    final reason = line.paused
        ? tr(
            'تم تعليق اقتراح الشراء مؤقتًا من شاشة الركود',
            'Reordering paused in slow stock',
          )
        : q == null
        ? tr('نحتاج سعرًا حديثًا', 'Current quote needed')
        : line.packCost == 0
        ? tr('راجع السعر ومضاعفات العبوة', 'Check pack multiple and price')
        : line.need == 0
        ? tr(
            'لا عجز محسوب. يمكن إدخال كمية تجربة لصنف جديد.',
            'No shortage. Enter a trial quantity for a new item.',
          )
        : line.units < line.need
        ? tr(
            'المتاح لا يغطي كل العجز أو الحد الأدنى',
            'Budget excludes part or all of this order',
          )
        : line.urgent
        ? tr('خطر نفاد قبل التوريد', 'May run out before delivery')
        : tr(
            'تغطية مدة التوريد والأمان والمراجعة',
            'Lead time, safety and review coverage',
          );
    final stock = (line.stock / 1000000).toStringAsFixed(3);
    final sales = (line.sold / 1000000).toStringAsFixed(3);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${line.name} · ${line.units} × ${tr("وحدة", "units")} · ${money(line.cost)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(reason),
            Text(
              tr(
                'صافي البيع $sales · المتاح $stock · الوارد ${line.rules.incoming} · العجز ${line.need} · طلبات مفتوحة ${line.requests}',
                'Net sold $sales · On hand $stock · Incoming ${line.rules.incoming} · Short ${line.need} · Open requests ${line.requests}',
              ),
            ),
            Text(
              line.days == null
                  ? tr(
                      'ثقة منخفضة · المتوسط على 28 يومًا تقويميًا',
                      'Low confidence · 28 calendar days',
                    )
                  : tr(
                      'متوسط على ${line.days} أيام توفر',
                      'Average over ${line.days} stocked days',
                    ),
            ),
            if (q != null)
              Text(
                '${basket!.suppliers[q.supplierId]} · ${q.source == "manual" ? tr("عرض يدوي", "Manual quote") : tr("شراء سابق", "Purchase")} · ${q.observedAt.toLocal().toString().split(" ").first} · ${money(line.packCost)} / ${line.size}',
              ),
            TextButton(
              onPressed: busy ? null : () => _edit(line),
              child: Text(
                tr(
                  'تعديل الكمية والمورد والمهلة',
                  'Adjust quantity, supplier and lead time',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _draft(Map<String, dynamic> draft) {
    final approved = draft['approved_at'] != null;
    final groups = draft['groups'] as Map<String, dynamic>;
    return ExpansionTile(
      title: Text(
        '${approved ? tr("معتمدة", "Approved") : tr("مسودة", "Draft")} · ${money(draft["total"] as int)}',
      ),
      subtitle: Text('${draft["created_at"]}'),
      children: [
        for (final g in groups.values) ...[
          Text('${g["name"]}'),
          for (final line in g['items'] as List)
            Text(
              '${line["name"]} × ${line["units"]} · ${money(line["cost"] as int)}',
            ),
        ],
        Wrap(
          children: [
            TextButton(
              onPressed: busy
                  ? null
                  : () => _run(() async {
                      final b = PlanBudget.fromJson(
                        draft['budget'] as Map<String, dynamic>,
                      );
                      for (final (i, v) in [
                        b.gross,
                        b.reserve,
                        b.obligations,
                      ].indexed) {
                        fields[i].text =
                            '${v ~/ 100}.${(v % 100).toString().padLeft(2, "0")}';
                      }
                      rules
                        ..clear()
                        ..addAll(PurchasePlanner.readRules(draft));
                      await _calculate();
                    }),
              child: Text(tr('إعادة الحساب والتعديل', 'Recalculate and edit')),
            ),
            if (!approved)
              FilledButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                        await service.approve(draft['id'] as String);
                        if (mounted) {
                          message = tr(
                            'تم الاعتماد. سجّل الاستلام من المشتريات عند وصول البضاعة.',
                            'Approved. Record receipt in Purchases on delivery.',
                          );
                        }
                      }),
                child: Text(tr('مراجعة واعتماد', 'Recheck and approve')),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      tr('الميزانية الإجمالية', 'Gross budget'),
      tr('الاحتياطي', 'Reserve'),
      tr('التزامات مستحقة', 'Due obligations'),
    ];
    final result = basket;
    return Scaffold(
      appBar: AppBar(title: Text(tr('سلة الشراء', 'Purchase planner'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'حدد ما تريد إنفاقه بعملة المتجر. لا تُخصم المبالغ من الخزينة عند حفظ السلة أو اعتمادها.',
              'Set your budget in store currency. Saving or approving a draft does not spend cash.',
            ),
          ),
          for (final (i, field) in fields.indexed)
            TextField(
              controller: field,
              enabled: !busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {
                basket = null;
                message = null;
              }),
              decoration: InputDecoration(labelText: labels[i]),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : () => _run(_calculate),
            child: Text(tr('حساب السلة', 'Calculate basket')),
          ),
          if (busy) const LinearProgressIndicator(),
          if (message != null) Text(message!),
          if (result != null) ...[
            Text(
              tr(
                'المتاح ${money(result.budget.free)} · المقترح ${money(result.total)} · الباقي ${money(result.budget.free - result.total)}',
                'Available ${money(result.budget.free)} · Proposed ${money(result.total)} · Left ${money(result.budget.free - result.total)}',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              tr(
                'تقدير قبل الضريبة حسب أولوية النفاد والطلبات والهامش. آخر حساب ${result.at.toLocal().toString().split(".").first}',
                'Pre-tax estimate ranked by shortage risk, requests and margin. Calculated ${result.at.toLocal().toString().split(".").first}',
              ),
            ),
            for (final group in result.groups.entries)
              Text(
                '${result.suppliers[group.key]} · ${money(group.value.fold<int>(0, (sum, l) => sum + l.cost))}',
              ),
            if (result.total > 0)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                        await service.save(result);
                        if (mounted) {
                          message = tr(
                            'تم حفظ السلة ضمن المسودات.',
                            'Basket saved to drafts.',
                          );
                        }
                      }),
                child: Text(tr('حفظ مسودة', 'Save draft')),
              ),
          ],
          if (drafts.isNotEmpty)
            ExpansionTile(
              title: Text(tr('المسودات والاعتمادات', 'Drafts and approvals')),
              children: drafts.reversed.map(_draft).toList(),
            ),
          if (result != null) ...[
            if (result.lines.isEmpty)
              Text(
                tr(
                  'لا توجد أصناف نشطة لهذا الفرع.',
                  'No active products in this branch.',
                ),
              ),
            for (final line in result.lines.where((l) => l.units > 0))
              _line(line),
            if (result.lines.any((l) => l.units == 0))
              ExpansionTile(
                title: Text(
                  tr(
                    'الأصناف المستبعدة وأسبابها',
                    'Excluded products and reasons',
                  ),
                ),
                children: result.lines
                    .where((l) => l.units == 0)
                    .map(_line)
                    .toList(),
              ),
          ],
        ],
      ),
    );
  }
}

class _OrderEditor extends StatefulWidget {
  const _OrderEditor(this.line, this.suppliers);
  final PlanLine line;
  final Map<String, String> suppliers;
  @override
  State<_OrderEditor> createState() => _EditorState();
}

class _EditorState extends State<_OrderEditor> {
  late final rules = widget.line.rules;
  late final values = [
    rules.lead,
    rules.safety,
    rules.review,
    rules.incoming,
    rules.minimum,
    rules.trial,
    rules.pack,
  ].map((n) => TextEditingController(text: n.toString())).toList();
  late String supplier =
      widget.line.offers.any((q) => q.supplierId == rules.supplier)
      ? rules.supplier!
      : '';
  bool invalid = false;
  @override
  void dispose() {
    for (final c in values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      context.tr('مهلة التوريد بالأيام', 'Lead days'),
      context.tr('أيام الأمان', 'Safety days'),
      context.tr('دورة المراجعة بالأيام', 'Review days'),
      context.tr('وارد مؤكد بالوحدات', 'Confirmed incoming units'),
      context.tr('أقل طلب بالوحدات', 'Minimum units'),
      context.tr('تجربة لصنف بلا مبيعات', 'Trial units if no sales'),
      context.tr('حجم العبوة، 0 لاستخدام العرض', 'Pack size, 0 for quote'),
    ];
    return AlertDialog(
      title: Text(widget.line.name),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButton<String>(
              isExpanded: true,
              value: supplier,
              onChanged: (id) => setState(() => supplier = id ?? ''),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(
                    context.tr('أقل تكلفة متاحة', 'Lowest valid cost'),
                  ),
                ),
                for (final q in widget.line.offers)
                  DropdownMenuItem(
                    value: q.supplierId,
                    child: Text(
                      '${widget.suppliers[q.supplierId]} · ${context.formatMoney(Money(q.unitCostMinor), includeCurrency: false)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
            for (final (i, c) in values.indexed)
              TextField(
                controller: c,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: labels[i]),
              ),
            if (invalid)
              Text(
                context.tr(
                  'تحقق من القيم. حد الأيام 365.',
                  'Check values. Maximum 365 days.',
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
            final n = values
                .map((c) => int.tryParse(c.text.trim()) ?? -1)
                .toList();
            if (n.any((v) => v < 0 || v > 1000000000) ||
                n.take(3).any((v) => v > 365)) {
              setState(() => invalid = true);
              return;
            }
            Navigator.pop(
              context,
              OrderRules(
                lead: n[0],
                safety: n[1],
                review: n[2],
                incoming: n[3],
                minimum: n[4],
                trial: n[5],
                pack: n[6],
                supplier: supplier.isEmpty ? null : supplier,
              ),
            );
          },
          child: Text(context.tr('إعادة الحساب', 'Recalculate')),
        ),
      ],
    );
  }
}
