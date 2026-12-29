import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/roll_allocation.dart';

class FabricRollsScreen extends StatefulWidget {
  const FabricRollsScreen({super.key, required this.scope});
  final CommercialScope scope;

  @override
  State<FabricRollsScreen> createState() => _FabricRollsScreenState();
}

class _CountRow {
  _CountRow({
    this.id,
    this.barcode = '',
    this.color = '',
    this.shade = '',
    this.width = '',
    this.location = '',
    this.length = '',
    this.source = '',
  });
  final String? id;
  final String barcode, color, shade, width, location, length, source;
}

class _RollEditor extends StatefulWidget {
  const _RollEditor({required this.scale, this.row});
  final int scale;
  final _CountRow? row;
  @override
  State<_RollEditor> createState() => _RollEditorState();
}

class _RollEditorState extends State<_RollEditor> {
  final form = GlobalKey<FormState>();
  late final barcode = TextEditingController(text: widget.row?.barcode);
  late final color = TextEditingController(text: widget.row?.color);
  late final shade = TextEditingController(text: widget.row?.shade);
  late final width = TextEditingController(text: widget.row?.width);
  late final location = TextEditingController(text: widget.row?.location);
  late final length = TextEditingController(text: widget.row?.length);
  late final source = TextEditingController(text: widget.row?.source);

  @override
  void dispose() {
    for (final c in [barcode, color, shade, width, location, length, source]) {
      c.dispose();
    }
    super.dispose();
  }

  String? requiredText(String? value) => (value ?? '').trim().isEmpty
      ? context.tr('هذا الحقل مطلوب', 'This field is required')
      : null;

  @override
  Widget build(BuildContext context) {
    final fields = <Widget>[
      TextFormField(
        controller: barcode,
        validator: requiredText,
        decoration: InputDecoration(
          labelText: context.tr('الباركود', 'Barcode'),
        ),
      ),
      TextFormField(
        controller: color,
        validator: requiredText,
        decoration: InputDecoration(labelText: context.tr('اللون', 'Color')),
      ),
      TextFormField(
        controller: shade,
        validator: requiredText,
        decoration: InputDecoration(
          labelText: context.tr('درجة الصبغة', 'Shade'),
        ),
      ),
      TextFormField(
        controller: width,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: context.tr('العرض بالملليمتر', 'Width (mm)'),
        ),
        validator: (v) => int.tryParse(v ?? '') == null || int.parse(v!) <= 0
            ? context.tr(
                'أدخل عرضًا صحيحًا موجبًا',
                'Enter a positive whole width',
              )
            : null,
      ),
      TextFormField(
        controller: location,
        validator: requiredText,
        decoration: InputDecoration(
          labelText: context.tr('الموقع', 'Location'),
        ),
      ),
      TextFormField(
        controller: length,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: context.tr('الطول بالمتر', 'Length (metres)'),
        ),
        validator: (v) {
          try {
            if (!parseQuantityInput(v ?? '', scale: widget.scale).isPositive) {
              throw ArgumentError();
            }
            return null;
          } catch (_) {
            return context.tr(
              'أدخل طولًا موجبًا صالحًا لوحدة الصنف',
              'Enter a positive length at the product unit scale',
            );
          }
        },
      ),
      TextFormField(
        controller: source,
        validator: requiredText,
        decoration: InputDecoration(
          labelText: context.tr('مصدر الاستلام', 'Receipt source'),
        ),
      ),
    ];
    return AlertDialog(
      title: Text(context.tr('بيانات اللفة', 'Roll details')),
      content: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: fields),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('إلغاء', 'Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) {
              return;
            }
            Navigator.pop(
              context,
              _CountRow(
                id: widget.row?.id,
                barcode: barcode.text.trim(),
                color: color.text.trim(),
                shade: shade.text.trim(),
                width: width.text.trim(),
                location: location.text.trim(),
                length: length.text.trim(),
                source: source.text.trim(),
              ),
            );
          },
          child: Text(context.tr('حفظ', 'Save')),
        ),
      ],
    );
  }
}

class _FabricRollsScreenState extends State<FabricRollsScreen> {
  late final service = RollAllocation(widget.scope);
  List<({String productId, String name})> positions = [];
  RollPosition? selected;
  List<_CountRow> count = [];
  List<Map<String, dynamic>> movements = [];
  ({int soldRaw, int wasteRaw, int rejected, int remnantSalesMinor})? metrics;
  final threshold = TextEditingController();
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    threshold.dispose();
    super.dispose();
  }

  String display(int raw, int scale) {
    final negative = raw < 0;
    var remainder = raw.abs() % scale;
    final whole = raw.abs() ~/ scale;
    var fraction = '';
    for (var i = 0; remainder != 0 && i < 12; i++) {
      remainder *= 10;
      fraction += '${remainder ~/ scale}';
      remainder %= scale;
    }
    return '${negative ? '-' : ''}$whole${fraction.isEmpty ? '' : '.$fraction'}';
  }

  String movementLabel(BuildContext context, Map<String, dynamic> movement) =>
      switch (movement['kind']) {
        'cut' => context.tr('قص', 'Cut'),
        'return' =>
          movement['damaged_raw'] == 0
              ? context.tr('قطعة مرتجعة', 'Returned piece')
              : context.tr('مرتجع تالف', 'Damaged return'),
        'cancel' => context.tr('إلغاء فاتورة', 'Cancellation'),
        'rejected' => context.tr('رفض لعدم توفر الطول', 'Length rejected'),
        _ => context.tr('جرد', 'Count'),
      };

  Future<void> load({String? productId}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await service.catalog();
      if (!mounted) {
        return;
      }
      final id = productId ?? selected?.productId;
      final match = id != null && data.any((p) => p.productId == id)
          ? await service.position(id)
          : null;
      if (!mounted) {
        return;
      }
      setState(() {
        positions = data;
        selected = match;
      });
      if (selected != null) {
        await select(selected!);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.tr(
            'تعذر تحميل اللفات. راجع الصلاحية وحاول مرة أخرى.',
            'Unable to load rolls. Check access and try again.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> select(RollPosition position) async {
    setState(() {
      selected = position;
      count = [
        for (final r in position.rolls)
          _CountRow(
            id: r.id,
            barcode: r.barcode,
            color: r.color,
            shade: r.shade,
            width: '${r.widthMm}',
            location: r.location,
            length: display(r.remainingRaw, position.scale),
            source: r.source,
          ),
      ];
      threshold.text = display(position.thresholdRaw, position.scale);
      movements = [];
      metrics = null;
    });
    try {
      final history = await service.movements(position.productId);
      final totals = await service.metrics(position.productId);
      if (mounted && selected?.productId == position.productId) {
        setState(() {
          movements = history;
          metrics = totals;
        });
      }
    } catch (_) {
      if (mounted && selected?.productId == position.productId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تعذر تحميل الحركات والمؤشرات.',
                'Unable to load movements and metrics.',
              ),
            ),
          ),
        );
      }
    }
  }

  int? get total {
    final p = selected;
    if (p == null) {
      return null;
    }
    try {
      return count.fold<int>(
        0,
        (sum, r) => sum + parseQuantityInput(r.length, scale: p.scale).rawValue,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> edit([int? index]) async {
    final p = selected;
    if (p == null) {
      return;
    }
    final row = await showDialog<_CountRow>(
      context: context,
      builder: (_) =>
          _RollEditor(scale: p.scale, row: index == null ? null : count[index]),
    );
    if (row == null || !mounted) {
      return;
    }
    setState(() {
      if (index == null) {
        count.add(row);
      } else {
        count[index] = row;
      }
    });
  }

  Future<void> reconcile() async {
    final p = selected;
    if (p == null || total != p.onHandRaw) {
      return;
    }
    try {
      final thresholdRaw = parseQuantityInput(
        threshold.text,
        scale: p.scale,
      ).rawValue;
      if (thresholdRaw < 0) {
        throw ArgumentError();
      }
      final barcodes = <String>{};
      final rows = <Roll>[];
      for (final r in count) {
        if (r.barcode.isEmpty ||
            !barcodes.add(r.barcode) ||
            r.color.isEmpty ||
            r.shade.isEmpty ||
            r.location.isEmpty ||
            r.source.isEmpty) {
          throw ArgumentError();
        }
        final previous = p.rolls.where((roll) => roll.id == r.id);
        final old = previous.isEmpty ? null : previous.first;
        rows.add(
          Roll(
            id: r.id ?? '',
            barcode: r.barcode,
            color: r.color,
            shade: r.shade,
            widthMm: int.parse(r.width),
            location: r.location,
            remainingRaw: parseQuantityInput(r.length, scale: p.scale).rawValue,
            source: r.source,
            originalRaw: old?.originalRaw ?? 0,
            version: old?.version ?? 0,
            remnant: old?.remnant ?? false,
          ),
        );
      }
      setState(() => busy = true);
      await service.reconcile(p, rows, thresholdRaw: thresholdRaw);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('تمت تسوية جرد اللفات.', 'Roll count reconciled.'),
          ),
        ),
      );
      await load(productId: p.productId);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تعذرت التسوية. تحقق من الحقول والباركود وحد الهدر، ثم حدّث الرصيد.',
                'Reconciliation failed. Check fields, unique barcodes and waste threshold, then refresh the stock.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = selected;
    final sum = total;
    final matches = p != null && sum == p.onHandRaw;
    final known = {
      if (p != null)
        for (final r in p.rolls) r.id: r,
    };
    final totals = metrics;
    final rate = totals == null || totals.soldRaw <= 0
        ? '—'
        : (totals.wasteRaw * 100 / totals.soldRaw).toStringAsFixed(2);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('إدارة لفات القماش', 'Fabric roll management')),
        actions: [
          IconButton(
            onPressed: busy ? null : () => load(),
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
          ),
        ],
      ),
      body: busy && positions.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (error != null) Text(error!),
                if (positions.isEmpty && error == null)
                  Text(
                    context.tr(
                      'لا توجد أصناف نشطة تتبع المخزون بوحدة المتر.',
                      'No active stock-tracked metre products.',
                    ),
                  ),
                if (positions.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey(p?.productId),
                    initialValue: p?.productId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.tr('الصنف', 'Product'),
                    ),
                    items: [
                      for (final item in positions)
                        DropdownMenuItem(
                          value: item.productId,
                          child: Text(item.name),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (id) {
                            if (id != null) {
                              load(productId: id);
                            }
                          },
                  ),
                if (p != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr(
                      'رصيد المخزن: ${display(p.onHandRaw, p.scale)} م · مجموع الجرد: ${sum == null ? '—' : display(sum, p.scale)} م',
                      'Stock balance: ${display(p.onHandRaw, p.scale)} m · Count total: ${sum == null ? '—' : display(sum, p.scale)} m',
                    ),
                  ),
                  Text(
                    matches
                        ? context.tr(
                            'الجرد يطابق الرصيد.',
                            'Count matches stock.',
                          )
                        : context.tr(
                            'يجب أن يطابق مجموع أطوال اللفات رصيد المخزن قبل التسوية؛ القص متوقف عند عدم المطابقة.',
                            'The roll lengths must match stock before reconciliation; cutting is blocked when they differ.',
                          ),
                  ),
                  Text(
                    p.enabled && p.balanced
                        ? context.tr(
                            'القص مفعّل ومتوازن.',
                            'Cutting is enabled and balanced.',
                          )
                        : context.tr(
                            'القص غير مفعّل أو يحتاج إلى تسوية.',
                            'Cutting is disabled or needs reconciliation.',
                          ),
                  ),
                  TextField(
                    controller: threshold,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'حد الهدر بالمتر',
                        'Waste threshold (metres)',
                      ),
                    ),
                  ),
                  Text(
                    context.tr(
                      'الباقي الأقل من الحد يُعزل كهدر ويظل ضمن رصيد المخزن الإجمالي.',
                      'A remainder below the threshold is quarantined as waste and remains in aggregate stock.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('الجرد الفعلي للفات', 'Physical roll count'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (var i = 0; i < count.length; i++)
                    Card(
                      child: ListTile(
                        title: Text(
                          '${count[i].barcode} · ${count[i].length} m',
                        ),
                        subtitle: Text(
                          [
                            count[i].color,
                            count[i].shade,
                            '${count[i].width} mm',
                            count[i].location,
                            count[i].source,
                            if (known[count[i].id] case final roll?) ...[
                              context.tr(
                                'الأصلي ${display(roll.originalRaw, p.scale)} م',
                                'Original ${display(roll.originalRaw, p.scale)} m',
                              ),
                              if (roll.remainingRaw < p.thresholdRaw)
                                context.tr('معزول', 'Quarantined')
                              else if (roll.remnant)
                                context.tr('بقية', 'Remnant'),
                            ],
                          ].join(' · '),
                        ),
                        onTap: busy ? null : () => edit(i),
                        trailing: IconButton(
                          icon: const Icon(AppIcons.delete),
                          tooltip: context.tr('حذف', 'Remove'),
                          onPressed: busy
                              ? null
                              : () => setState(() => count.removeAt(i)),
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => edit(),
                        icon: const Icon(AppIcons.add),
                        label: Text(context.tr('إضافة لفة', 'Add roll')),
                      ),
                      FilledButton.icon(
                        onPressed: busy || !matches ? null : reconcile,
                        icon: const Icon(AppIcons.save),
                        label: Text(
                          context.tr('تسوية الجرد', 'Reconcile count'),
                        ),
                      ),
                    ],
                  ),
                  if (!p.enabled)
                    Text(
                      context.tr(
                        'حفظ أول جرد يفعّل البيع باللفة لهذا الصنف ويمنع العودة للبيع الإجمالي.',
                        'Saving the first count requires a roll for every future sale of this product.',
                      ),
                    ),
                  if (metrics case final m?) ...[
                    const SizedBox(height: 20),
                    Text(
                      context.tr(
                        'مؤشرات الصنف في الفرع',
                        'Product metrics in this branch',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      context.tr(
                        'المباع ${display(m.soldRaw, p.scale)} م · الهدر ${display(m.wasteRaw, p.scale)} م · الطلبات المرفوضة ${m.rejected} · مبيعات البواقي ${context.formatMoney(Money(m.remnantSalesMinor))}',
                        'Sold ${display(m.soldRaw, p.scale)} m · Waste ${display(m.wasteRaw, p.scale)} m · Rejected requests ${m.rejected} · Remnant sales ${context.formatMoney(Money(m.remnantSalesMinor))}',
                      ),
                    ),
                    Text(
                      context.tr(
                        'الهدر لكل ١٠٠ متر مباع · $rate م',
                        'Waste per 100 m sold · $rate m',
                      ),
                    ),
                  ],
                  ExpansionTile(
                    title: Text(context.tr('حركات اللفات', 'Roll movements')),
                    children: [
                      if (movements.isEmpty)
                        Text(context.tr('لا توجد حركات.', 'No movements.')),
                      for (final movement in movements.reversed)
                        ListTile(
                          title: Text(
                            '${movementLabel(context, movement)} · ${movement['barcode'] ?? '—'}',
                          ),
                          subtitle: Text(
                            '${movement['at'] ?? ''} · ${movement['actor_id'] ?? ''} · ${movement['sale_id'] ?? ''}',
                          ),
                          trailing: movement['delta_raw'] is int
                              ? Text(
                                  display(
                                    movement['delta_raw'] as int,
                                    p.scale,
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
