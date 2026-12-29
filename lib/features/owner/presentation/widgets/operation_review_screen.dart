import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/operation_review.dart';

class OperationReviewScreen extends StatefulWidget {
  const OperationReviewScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<OperationReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends State<OperationReviewScreen> {
  late final service = OperationReviewService(widget.scope);
  List<ReviewAlert> items = [];
  Map<String, ReviewData> settings = {};
  bool busy = true, failed = false;
  int tab = 0;
  String tr(String ar, String en) => context.tr(ar, en);
  String label(String key) => switch (key) {
    'returns' => tr('نسبة المرتجعات', 'Return rate'),
    'variance' => tr('تكرار فرق الدرج', 'Repeated drawer variance'),
    'discount' => tr(
      'خصومات متكررة من نفس الحساب',
      'Repeated discounts by one account',
    ),
    'cancellation' => tr('إلغاء بعد التحصيل', 'Cancellation after payment'),
    'below_cost' => tr('بيع دون التكلفة المثبتة', 'Sale below recorded cost'),
    'adjustment' => tr('تكرار تسوية المخزون', 'Frequent stock adjustments'),
    'outside_hours' => tr(
      'بيع خارج مواعيد العمل',
      'Sales outside working hours',
    ),
    'in_review' => tr('تحت المراجعة', 'In review'),
    'justified' => tr('مبرر', 'Justified'),
    'needs_action' => tr('يحتاج إجراء', 'Needs action'),
    'clock' => tr('توقيت الوردية', 'Shift timing'),
    _ => tr('جديد', 'New'),
  };
  String time(DateTime d) => d.toString().substring(0, 16);
  String money(int n) => context.formatMoney(Money(n));
  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload([Future<void> Function()? change]) async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (change != null) {
        await change();
      }
      settings = await service.rules();
      items = await service.load();
    } catch (_) {
      failed = true;
      items = [];
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget setting(String key) {
    final row = settings[key]!;
    var enabled = row['enabled'] == true;
    final amount = key == 'variance' || key == 'discount';
    final raw = row['threshold'] as int?;
    var threshold = raw == null
        ? ''
        : amount
        ? (raw / 100).toStringAsFixed(2)
        : raw.toString();
    var from = (row['start'] ?? 9).toString(),
        to = (row['end'] ?? 21).toString();
    String? error;
    return StatefulBuilder(
      builder: (context, update) => Card(
        child: ExpansionTile(
          title: Text(label(key)),
          subtitle: Text(
            row['enabled'] == true
                ? tr('مفعلة', 'Enabled')
                : tr('متوقفة', 'Disabled'),
          ),
          childrenPadding: const EdgeInsets.all(14),
          children: [
            SwitchListTile(
              title: Text(tr('تشغيل القاعدة', 'Enable rule')),
              value: enabled,
              onChanged: (v) => update(() => enabled = v),
            ),
            if (key == 'returns')
              Text(
                tr(
                  '10 ورديات مرجعية مماثلة و30 فاتورة حالية على الأقل. يجب تجاوز 5٪ وثلاثة أضعاف النسبة المرجعية معًا.',
                  'At least 10 comparable shifts and 30 current invoices. The rate must exceed both 5% and three times the baseline.',
                ),
              ),
            if (amount || key == 'adjustment')
              TextFormField(
                initialValue: threshold,
                onChanged: (v) => threshold = v,
                keyboardType: TextInputType.numberWithOptions(decimal: amount),
                decoration: InputDecoration(
                  labelText: key == 'variance'
                      ? tr(
                          'أقل فرق متكرر بالقيمة المطلقة',
                          'Minimum absolute variance',
                        )
                      : amount
                      ? tr(
                          'أقل خصم لكل فاتورة من فاتورتين أو أكثر',
                          'Minimum discount per invoice, two or more invoices',
                        )
                      : tr(
                          'عدد التسويات خلال وردية',
                          'Adjustment count per shift',
                        ),
                ),
              ),
            if (key == 'outside_hours') ...[
              TextFormField(
                initialValue: from,
                onChanged: (v) => from = v,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('ساعة الفتح من 0 إلى 23', 'Opening hour 0–23'),
                ),
              ),
              TextFormField(
                initialValue: to,
                onChanged: (v) => to = v,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr(
                    'ساعة الإغلاق من 0 إلى 23',
                    'Closing hour 0–23',
                  ),
                ),
              ),
            ],
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton(
              onPressed: () {
                int? limit;
                final start = int.tryParse(from), end = int.tryParse(to);
                try {
                  if (enabled && (amount || key == 'adjustment')) {
                    limit = amount
                        ? parseOptionalNonNegativeMoney(threshold)?.minorUnits
                        : int.tryParse(threshold);
                    if (limit == null || limit <= 0) {
                      throw const FormatException();
                    }
                  }
                  if (enabled &&
                      key == 'outside_hours' &&
                      (start == null ||
                          end == null ||
                          start == end ||
                          start < 0 ||
                          start > 23 ||
                          end < 0 ||
                          end > 23)) {
                    throw const FormatException();
                  }
                } catch (_) {
                  update(
                    () => error = tr(
                      'تحقق من حدود القاعدة',
                      'Check rule thresholds',
                    ),
                  );
                  return;
                }
                reload(
                  () => service.setRule(
                    key,
                    enabled: enabled,
                    threshold: limit,
                    startHour: key == 'outside_hours' ? start : null,
                    endHour: key == 'outside_hours' ? end : null,
                  ),
                );
              },
              child: Text(tr('حفظ القاعدة', 'Save rule')),
            ),
          ],
        ),
      ),
    );
  }

  Widget card(ReviewAlert a) {
    final metrics = [
      if (a.rule == 'variance')
        tr(
          'الفرق ${money(a.numerator)} · الحد ${money(a.denominator)}',
          'Variance ${money(a.numerator)} · threshold ${money(a.denominator)}',
        )
      else if (a.denominator > 0)
        '${a.numerator} / ${a.denominator}'
      else
        '${a.numerator}',
      if (a.baselineDenominator > 0)
        tr(
          'المرجع ${a.baselineNumerator} / ${a.baselineDenominator}',
          'Baseline ${a.baselineNumerator} / ${a.baselineDenominator}',
        ),
      if (a.rule == 'discount' && a.threshold != null)
        tr(
          'حد الخصم ${money(a.threshold!)}',
          'Discount threshold ${money(a.threshold!)}',
        ),
      if (a.rule == 'adjustment')
        tr('الحد ${a.threshold}', 'Threshold ${a.threshold}'),
    ];
    if (a.insufficient) {
      return ListTile(
        title: Text(tr('بيانات غير كافية', 'Insufficient data')),
        subtitle: Text(
          tr(
            'تحقق من المزامنة وتداخل الورديات وحجم العينة قبل المقارنة.',
            'Check sync, shift overlaps and sample size before comparing.',
          ),
        ),
      );
    }
    var status = a.status == 'new' ? 'in_review' : a.status;
    var reason = '';
    bool invalid = false;
    Future<List<({String label, String details})>>? documents;
    return StatefulBuilder(
      key: ValueKey(a.id),
      builder: (context, update) => Card(
        child: ExpansionTile(
          title: Text(label(a.rule)),
          subtitle: Text(
            [
              label(a.status),
              if (a.archived) tr('سجل سابق', 'Archived'),
              ...metrics,
            ].join(' · '),
          ),
          childrenPadding: const EdgeInsets.all(14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('عملية تحتاج مراجعة', 'Operation needs review'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${time(a.start)} — ${time(a.end)}'),
            if (a.referenceStart != null)
              Text(
                "${tr('فترة المرجع', 'Baseline period')} · ${time(a.referenceStart!)} — ${time(a.referenceEnd!)}",
              ),
            if (documents == null)
              TextButton(
                onPressed: () {
                  final pending = service.documents(a.id);
                  update(() {
                    documents = pending;
                  });
                },
                child: Text(tr('افتح المستندات المؤيدة', 'Open evidence')),
              )
            else
              FutureBuilder(
                future: documents,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Text(
                      tr('تعذر عرض المستندات', 'Evidence unavailable'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const LinearProgressIndicator();
                  }
                  return Column(
                    children: [
                      for (final doc in snapshot.data!)
                        ListTile(
                          title: Text(doc.label),
                          subtitle: Text(doc.details),
                        ),
                    ],
                  );
                },
              ),
            for (final event in a.history)
              ListTile(
                title: Text(
                  '${label(event['status'] as String)} · ${event['reason']}',
                ),
                subtitle: Text(
                  "${event['by']} · ${time(DateTime.parse(event['at'] as String).toLocal())}",
                ),
              ),
            if (!a.archived) ...[
              DropdownButtonFormField<String>(
                initialValue: status,
                isExpanded: true,
                items: [
                  for (final s in ['in_review', 'justified', 'needs_action'])
                    DropdownMenuItem(value: s, child: Text(label(s))),
                ],
                onChanged: (v) => status = v ?? status,
              ),
              TextField(
                maxLength: 400,
                onChanged: (v) => reason = v,
                decoration: InputDecoration(
                  labelText: tr('سبب القرار', 'Decision reason'),
                  errorText: invalid
                      ? tr('السبب مطلوب', 'Reason required')
                      : null,
                ),
              ),
              FilledButton.tonal(
                onPressed: () {
                  if (reason.trim().isEmpty) {
                    update(() => invalid = true);
                    return;
                  }
                  reload(
                    () => service.decide(
                      a.id,
                      status,
                      reason,
                      expectedVersion: a.history.length,
                    ),
                  );
                },
                child: Text(tr('حفظ المراجعة', 'Save review')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      tr('مفتوح', 'Open'),
      tr('السجل', 'History'),
      tr('القواعد', 'Rules'),
    ];
    final visible = items
        .where(
          (a) => tab == 0
              ? a.isOpen || a.insufficient
              : !a.insufficient && !a.isOpen,
        )
        .toList();
    final justified = items.where((r) => r.status == 'justified').length;
    final action = items.where((r) => r.status == 'needs_action').length;
    final durations = [
      for (final a in items)
        if (a.createdAt != null &&
            a.history.isNotEmpty &&
            (a.status == 'justified' || a.status == 'needs_action'))
          DateTime.parse(a.history.last['at'] as String)
              .difference(a.createdAt!)
              .inMinutes,
    ].where((m) => m >= 0).toList();
    final average = durations.isEmpty
        ? null
        : durations.reduce((a, b) => a + b) ~/ durations.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('مراجعة العمليات', 'Operation reviews')),
        actions: [
          IconButton(
            tooltip: tr('تحديث', 'Refresh'),
            onPressed: busy ? null : reload,
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? Center(
              child: Text(
                tr(
                  'تعذر إتمام المراجعة. حدّث البيانات.',
                  'Review unavailable. Refresh the data.',
                ),
              ),
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      tr(
                        'المقارنة لعمليات الفرع بتوقيته خلال ورديات مغلقة غير متداخلة. القرار لا يغيّر الحركة أو الموافقات.',
                        'Based on branch-local, non-overlapping closed shifts. Decisions leave the original documents and approvals unchanged.',
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (i, l) in labels.indexed)
                          ChoiceChip(
                            label: Text(l),
                            selected: tab == i,
                            onSelected: (_) => setState(() => tab = i),
                          ),
                      ],
                    ),
                    if (tab == 2)
                      for (final k in reviewRuleKeys) setting(k)
                    else ...[
                      if (tab == 1)
                        Text(
                          tr(
                            'مبرر $justified · يحتاج إجراء $action',
                            'Justified $justified · Needs action $action',
                          ),
                        ),
                      if (tab == 1 && average != null)
                        Text(
                          tr(
                            'متوسط زمن اتخاذ القرار $average دقيقة',
                            'Average time to decision $average min',
                          ),
                        ),
                      if (visible.isEmpty)
                        Text(
                          tr(
                            'لا توجد حالات في هذه القائمة',
                            'No cases in this list',
                          ),
                        ),
                      for (final item in visible) card(item),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
