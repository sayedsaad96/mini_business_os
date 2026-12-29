import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/missed_demand.dart';

class MissedDemandScreen extends StatefulWidget {
  const MissedDemandScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<MissedDemandScreen> createState() => _MissedDemandScreenState();
}

class _MissedDemandScreenState extends State<MissedDemandScreen> {
  late final MissedDemandService service;
  List<Map<String, dynamic>> rows = [];
  Map<String, int> totals = {}, remaining = {};
  Set<String> availableIds = {};
  int days = 30;
  bool busy = true, arrivals = false;
  String? error;
  @override
  void initState() {
    super.initState();
    service = MissedDemandService(widget.scope);
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await service.list(days: days);
      final t = await service.summary();
      final rem = await service.remainingByDemand();
      final available = await service.availableDemandIds();
      if (mounted) {
        setState(() {
          rows = r;
          totals = t;
          remaining = rem;
          availableIds = available;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.tr(
            'تعذر تحميل الطلبات.',
            'Could not load requests.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
      await load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تعذر تنفيذ الإجراء. تحقق من الصلاحية والكمية.',
                'Could not complete the action. Check permissions and quantity.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> mapProduct(Map<String, dynamic> demand) async {
    try {
      final products = await service.productOptions();
      if (!mounted) {
        return;
      }
      final id = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(context.tr('اختر الصنف المطابق', 'Choose matching item')),
          children: products
              .map(
                (p) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, p['id']),
                  child: Text('${p['name']}'),
                ),
              )
              .toList(),
        ),
      );
      if (id != null) {
        await run(() => service.mapProduct(demand['id'] as String, id));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'تحتاج صلاحية إدارة الأصناف.',
                'Item management permission is required.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> allocate(Map<String, dynamic> demand) async {
    final product = demand['product_id'];
    if (product is! String) {
      return;
    }
    try {
      final lines = await service.saleOptions(
        product,
        since: DateTime.parse(demand['created_at'] as String),
      );
      if (!mounted) {
        return;
      }
      if (lines.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'لا توجد بنود بيع مؤكدة لهذا الصنف.',
                'No confirmed sale lines for this item.',
              ),
            ),
          ),
        );
        return;
      }
      final chosen = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(
            context.tr('اختر بند فاتورة مؤكدة', 'Choose a confirmed sale line'),
          ),
          children: lines
              .map(
                (l) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, l),
                  child: Text(
                    '${l['invoice_number']} — ${l['quantity_value']}/${l['quantity_scale']} ${l['unit_name']}',
                  ),
                ),
              )
              .toList(),
        ),
      );
      if (chosen == null || !mounted) {
        return;
      }
      final controller = TextEditingController();
      final raw = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            context.tr('الكمية بوحدة الفاتورة', 'Quantity in invoice units'),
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
              child: Text(context.tr('ربط', 'Allocate')),
            ),
          ],
        ),
      );
      controller.dispose();
      if (raw == null) {
        return;
      }
      final scale = chosen['quantity_scale'] as int;
      final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(raw.trim());
      if (match == null) {
        throw const FormatException();
      }
      final whole = int.parse(match.group(1)!);
      if (whole > 1000000000) {
        throw const FormatException();
      }
      final numerator =
          whole * 1000 + int.parse((match.group(2) ?? '').padRight(3, '0'));
      if (numerator * scale % 1000 != 0) {
        throw const FormatException();
      }
      final key = const Uuid().v4();
      await run(
        () => service.allocate(
          id: key,
          demandId: demand['id'] as String,
          saleItemId: chosen['id'] as String,
          quantity: numerator * scale ~/ 1000,
          scale: scale,
          baseMultiplier: chosen['base_unit_multiplier'] as int,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('تعذر ربط البيع.', 'Could not allocate sale.'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups =
        <String, ({int count, int quantity, int scale, int value})>{};
    var unknown = 0, potential = 0;
    for (final d in rows) {
      final key = '${d['name']} — ${d['unit_name'] ?? ''}';
      final scale = d['scale'] as int;
      final groupKey = '$key / $scale';
      final old = groups[groupKey];
      final price = d['price_minor'];
      final value = price is int
          ? (BigInt.from(price) *
                    BigInt.from(d['quantity'] as int) ~/
                    BigInt.from(scale))
                .toInt()
          : 0;
      groups[groupKey] = (
        count: (old?.count ?? 0) + 1,
        quantity: (old?.quantity ?? 0) + (d['quantity'] as int),
        scale: scale,
        value: (old?.value ?? 0) + value,
      );
      if (price is int) {
        potential += value;
      } else {
        unknown++;
      }
    }
    final ranked = groups.entries.toList()
      ..sort((a, b) {
        final count = b.value.count.compareTo(a.value.count);
        if (count != 0) return count;
        final qty = (BigInt.from(b.value.quantity) * BigInt.from(a.value.scale))
            .compareTo(
              BigInt.from(a.value.quantity) * BigInt.from(b.value.scale),
            );
        return qty != 0 ? qty : b.value.value.compareTo(a.value.value);
      });
    final sold = rows
        .where(
          (d) =>
              (remaining[d['id']] ?? d['base_quantity'] as int) <
              (d['base_quantity'] as int),
        )
        .length;
    final shown = arrivals
        ? rows.where((r) => availableIds.contains(r['id'])).toList()
        : rows;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('المبيعات الضائعة', 'Missed sales')),
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(child: Text(error!))
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(context.tr('٧ أيام', '7 days')),
                        selected: days == 7,
                        onSelected: (_) {
                          days = 7;
                          load();
                        },
                      ),
                      ChoiceChip(
                        label: Text(context.tr('٣٠ يومًا', '30 days')),
                        selected: days == 30,
                        onSelected: (_) {
                          days = 30;
                          load();
                        },
                      ),
                      FilterChip(
                        label: Text(context.tr('وصلت البضاعة', 'Arrivals')),
                        selected: arrivals,
                        onSelected: (v) => setState(() => arrivals = v),
                      ),
                    ],
                  ),
                  Text(
                    context.tr(
                      'الطلبات: ${rows.length} · غير معروف السعر: $unknown · القيمة المحتملة: ${(potential / 100).toStringAsFixed(2)}',
                      'Requests: ${rows.length} · Unknown price: $unknown · Potential: ${(potential / 100).toStringAsFixed(2)}',
                    ),
                  ),
                  Text(
                    context.tr(
                      'طلبات لها بيع: $sold من ${rows.length}',
                      'Requests with a sale: $sold of ${rows.length}',
                    ),
                  ),
                  Text(
                    context.tr(
                      'قيمة البيع المؤكد بعد المرتجعات (كل الفترات): ${((totals['recovered_minor'] ?? 0) / 100).toStringAsFixed(2)}',
                      'Confirmed sales net of returns (all time): ${((totals['recovered_minor'] ?? 0) / 100).toStringAsFixed(2)}',
                    ),
                  ),
                  ...ranked.map(
                    (g) => Text(
                      '${g.key.split(" / ").first} · ${context.tr("طلبات", "Requests")} ${g.value.count} · ${context.tr("كمية", "Qty")} ${(g.value.quantity / g.value.scale).toStringAsFixed(3)} · ${context.tr("قيمة تقديرية", "Potential")} ${(g.value.value / 100).toStringAsFixed(2)}',
                    ),
                  ),
                  ...shown.map(
                    (d) => Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${d['name']} — ${d['quantity']}/${d['scale']} ${d['unit_name'] ?? ''}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Builder(
                              builder: (context) {
                                final n = remaining[d['id']];
                                final status = d['status'] == 'closed'
                                    ? context.tr('مغلق', 'Closed')
                                    : n == 0
                                    ? context.tr('مكتمل', 'Completed')
                                    : n != null &&
                                          n < (d['base_quantity'] as int)
                                    ? context.tr('بيع جزئي', 'Partially sold')
                                    : availableIds.contains(d['id'])
                                    ? context.tr('توفر', 'Available')
                                    : context.tr('مفتوح', 'Open');
                                return Text(status);
                              },
                            ),
                            if (d['contact_consent'] == true &&
                                d['phone'] != null)
                              Text(
                                context.tr(
                                  'وافق على التواصل: ${d['phone']}',
                                  'Contact consent: ${d['phone']}',
                                ),
                              ),
                            ExpansionTile(
                              title: Text(
                                context.tr('سجل التغييرات', 'Change history'),
                              ),
                              children: [
                                for (final h in (d['history'] as List? ?? []))
                                  ListTile(
                                    title: Text(
                                      '${h['status'] ?? h['action'] ?? ''}',
                                    ),
                                    subtitle: Text('${h['at'] ?? ''}'),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (d['product_id'] == null)
                                  TextButton(
                                    onPressed: () => mapProduct(d),
                                    child: Text(
                                      context.tr('مطابقة الصنف', 'Match item'),
                                    ),
                                  ),
                                if (d['product_id'] != null &&
                                    d['status'] != 'closed')
                                  TextButton(
                                    onPressed: () => allocate(d),
                                    child: Text(
                                      context.tr('ربط ببيع', 'Link sale'),
                                    ),
                                  ),
                                if (d['status'] != 'closed')
                                  TextButton(
                                    onPressed: () => run(
                                      () => service.setStatus(
                                        d['id'] as String,
                                        'available',
                                      ),
                                    ),
                                    child: Text(
                                      context.tr(
                                        'وصلت البضاعة',
                                        'Mark available',
                                      ),
                                    ),
                                  ),
                                if (d['status'] != 'closed')
                                  TextButton(
                                    onPressed: () => run(
                                      () => service.setStatus(
                                        d['id'] as String,
                                        'closed',
                                      ),
                                    ),
                                    child: Text(context.tr('إغلاق', 'Close')),
                                  ),
                                if (d['status'] == 'closed')
                                  TextButton(
                                    onPressed: () => run(
                                      () => service.setStatus(
                                        d['id'] as String,
                                        'open',
                                      ),
                                    ),
                                    child: Text(
                                      context.tr('إعادة فتح', 'Reopen'),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
