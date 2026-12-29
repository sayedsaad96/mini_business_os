import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/money/money.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/presentation/feature_gate.dart';
import '../../../inventory/presentation/screens/fabric_rolls_screen.dart';
import '../../../inventory/presentation/screens/slow_stock_screen.dart';
import '../../../parties/presentation/screens/collection_followup_screen.dart';
import '../../../products/presentation/screens/replacement_pricing_screen.dart';
import '../../../purchases/presentation/screens/purchase_planner_screen.dart';
import '../../../sales/presentation/widgets/missed_demand_screen.dart';
import '../../domain/models/opportunity.dart';
import '../../domain/services/opportunity_service.dart';
import '../../domain/services/value_summary.dart';
import 'daily_digest_screen.dart';
import 'operation_review_screen.dart';

String _label(ValueKind kind, bool en) => switch (kind) {
  ValueKind.collections =>
    en ? 'Follow up due balances' : 'تابع الاستحقاقات ووعود السداد',
  ValueKind.reviews => en ? 'Review branch operations' : 'راجع عمليات الفرع',
  ValueKind.requests =>
    en ? 'Review missed requests' : 'راجع الطلبات غير المتوفرة',
  ValueKind.prices =>
    en
        ? 'Check prices below replacement cost'
        : 'راجع الأسعار الأقل من تكلفة التعويض',
  ValueKind.draft => en ? 'Review purchase drafts' : 'راجع مسودات الشراء',
  ValueKind.stock => en ? 'Review slow stock' : 'راجع البضاعة الراكدة',
  ValueKind.digest => en ? 'Prepare the daily digest' : 'جهّز ملخص اليوم',
};

IconData _icon(ValueKind kind) => switch (kind) {
  ValueKind.collections => AppIcons.treasury,
  ValueKind.reviews => AppIcons.audit,
  ValueKind.requests => AppIcons.sales,
  ValueKind.prices => AppIcons.price,
  ValueKind.draft => AppIcons.cart,
  ValueKind.stock => AppIcons.inventory,
  ValueKind.digest => AppIcons.calendar,
};

Future<void> _open(
  BuildContext context,
  ValueFeature feature,
  AppCapability permission, {
  bool monthly = false,
}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => FeatureGate(
        feature: feature,
        capability: permission,
        hidden: Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Text(
              context.tr(
                'يتطلب الوصول صلاحية سارية',
                'Current access required',
              ),
            ),
          ),
        ),
        builder: (_, scope) => switch (feature) {
          ValueFeature.verticalTools => FabricRollsScreen(scope: scope),
          ValueFeature.collections => CollectionFollowupScreen(scope: scope),
          ValueFeature.reviewAlerts => OperationReviewScreen(scope: scope),
          ValueFeature.lostSales => MissedDemandScreen(scope: scope),
          ValueFeature.purchasePlanner => PurchasePlannerScreen(scope: scope),
          ValueFeature.replacementCost => ReplacementPricingScreen(
            scope: scope,
          ),
          ValueFeature.slowStock => SlowStockScreen(scope: scope),
          ValueFeature.opportunities =>
            monthly ? _MonthlyReport(scope) : OpportunitiesView(scope: scope),
          ValueFeature.ownerDigest => DailyDigestScreen(
            scope: scope,
            actionLabel: _label,
            onOpen: (context, item) =>
                _open(context, item.source, item.capability),
          ),
        },
      ),
    ),
  );
}

class OwnerTools extends StatelessWidget {
  const OwnerTools({super.key});
  @override
  Widget build(BuildContext context) {
    if (!CommercialScope.configured) {
      return const SizedBox.shrink();
    }
    Widget shortcut(
      ValueFeature feature,
      AppCapability permission,
      IconData icon,
      String label,
    ) => FeatureGate(
      feature: feature,
      capability: permission,
      builder: (context, _) => TextButton.icon(
        onPressed: () => _open(context, feature, permission),
        icon: Icon(icon),
        label: Text(label),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            shortcut(
              ValueFeature.ownerDigest,
              AppCapability.viewOwnerControl,
              AppIcons.calendar,
              context.tr('ملخص المالك اليومي', 'Daily owner digest'),
            ),
            shortcut(
              ValueFeature.slowStock,
              AppCapability.viewProfitReports,
              AppIcons.inventory,
              context.tr('البضاعة الراكدة', 'Slow stock'),
            ),
            FeatureGate(
              feature: ValueFeature.collections,
              capability: AppCapability.recordReceipt,
              builder: (_, scope) => shortcut(
                ValueFeature.collections,
                AppCapability.viewReports,
                AppIcons.treasury,
                context.tr('متابعة اليوم', 'Collection follow-ups'),
              ),
            ),
            shortcut(
              ValueFeature.verticalTools,
              AppCapability.manageInventory,
              AppIcons.inventory,
              context.tr('لفات القماش', 'Fabric rolls'),
            ),
            shortcut(
              ValueFeature.reviewAlerts,
              AppCapability.viewAuditLogs,
              AppIcons.audit,
              context.tr('مراجعة العمليات', 'Operation reviews'),
            ),
          ],
        ),
        FeatureGate(
          feature: ValueFeature.opportunities,
          capability: AppCapability.viewOwnerControl,
          builder: (_, scope) => OpportunitiesView(scope: scope, compact: true),
        ),
      ],
    );
  }
}

class OpportunitiesView extends StatefulWidget {
  const OpportunitiesView({
    super.key,
    required this.scope,
    this.compact = false,
  });
  final CommercialScope scope;
  final bool compact;
  @override
  State<OpportunitiesView> createState() => _OpportunitiesViewState();
}

class _OpportunitiesViewState extends State<OpportunitiesView> {
  late final service = OpportunityService(widget.scope);
  List<Opportunity> items = [];
  Map<String, List> histories = {};
  bool busy = true, failed = false;
  String branch = '';
  OpportunityState filter = OpportunityState.open;
  String tr(String ar, String en) => context.tr(ar, en);
  String status(OpportunityState state) => switch (state) {
    OpportunityState.open => tr('مفتوحة', 'Open'),
    OpportunityState.snoozed => tr('مؤجلة', 'Snoozed'),
    OpportunityState.reviewed => tr('تمت المراجعة', 'Reviewed'),
  };

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({Opportunity? item, OpportunityState? state}) async {
    if (!mounted) {
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (item != null) {
        await service.mark(item, state!);
      }
      final result = await service.load();
      final db = widget.scope.db;
      final row = await (db.select(
        db.branches,
      )..where((b) => b.id.equals(widget.scope.branchId))).getSingle();
      final changes = widget.compact
          ? <Map<String, dynamic>>[]
          : await widget.scope.rows('opportunity_reviews');
      if (!mounted) {
        return;
      }
      branch = row.name;
      items = result;
      histories = {
        for (final r in changes) (r['id'] as String): r['history'] as List,
      };
    } catch (_) {
      items = [];
      failed = true;
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> _details(Opportunity? item, {bool monthly = false}) async {
    await _open(
      context,
      item?.source ?? ValueFeature.opportunities,
      item?.capability ?? AppCapability.viewOwnerControl,
      monthly: monthly,
    );
    if (mounted) {
      await _reload();
    }
  }

  Widget card(Opportunity item) {
    final theme = Theme.of(context);
    final info = [
      if (item.urgent)
        tr('أولوية', 'Priority')
      else if (item.due)
        tr('حان موعد المراجعة', 'Review due'),
      if (item.kind != ValueKind.digest)
        tr('العدد ${item.count}', 'Count ${item.count}'),
      if (item.kind == ValueKind.draft) tr('آخر مسودة', 'Latest draft'),
      if (item.estimated) tr('تقديري', 'Estimated'),
      if (item.amountMinor != null)
        context.formatMoney(Money(item.amountMinor!)),
      if (item.kind == ValueKind.stock && item.amountMinor == null)
        tr('التكلفة غير مكتملة', 'Incomplete cost'),
      if (!widget.compact) item.period,
    ];
    final history = histories[item.key] ?? [];
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              _icon(item.kind),
              color: item.urgent
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
            title: Text(_label(item.kind, context.isEnglish)),
            subtitle: info.isEmpty ? null : Text(info.join('  ·  ')),
            onTap: () => _details(item),
          ),
          if (!widget.compact) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
              child: Wrap(
                spacing: 6,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _details(item),
                    child: Text(tr('افتح التفاصيل', 'Open details')),
                  ),
                  if (filter == OpportunityState.open) ...[
                    TextButton(
                      onPressed: () =>
                          _reload(item: item, state: OpportunityState.snoozed),
                      child: Text(tr('أجّل ٢٤ ساعة', 'Snooze 24h')),
                    ),
                    TextButton(
                      onPressed: () =>
                          _reload(item: item, state: OpportunityState.reviewed),
                      child: Text(status(OpportunityState.reviewed)),
                    ),
                  ] else
                    TextButton(
                      onPressed: () =>
                          _reload(item: item, state: OpportunityState.open),
                      child: Text(tr('إعادة فتح', 'Reopen')),
                    ),
                ],
              ),
            ),
            if (history.isNotEmpty)
              ExpansionTile(
                title: Text(tr('سجل المراجعة', 'Review history')),
                children: [
                  for (final r in history.reversed)
                    ListTile(
                      title: Text(
                        status(
                          OpportunityState.values.byName(r['state'] as String),
                        ),
                      ),
                      subtitle: Text(
                        "${r['user_id']} · ${DateTime.parse(r['at'] as String).toLocal()}",
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = tr('فرص الربح وتقليل الخسائر', 'Profit opportunities');
    final visible = items.where((e) => e.state == filter);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.compact ? title : branch,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: tr('تحديث الفرص', 'Refresh opportunities'),
              onPressed: busy ? null : _reload,
              icon: const Icon(AppIcons.refresh),
            ),
          ],
        ),
        if (busy)
          const LinearProgressIndicator()
        else if (failed)
          Text(
            tr(
              'تعذّر تحميل الفرص. راجع الصلاحيات وأعد المحاولة.',
              'Unable to load opportunities. Check access and retry.',
            ),
          )
        else ...[
          if (items.isNotEmpty)
            Text(
              '${widget.compact ? branch : ''}  ${tr('آخر فحص', 'Checked')} ${items.first.updatedAt.toLocal().toString().substring(0, 16)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (!widget.compact) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _details(null, monthly: true),
                icon: const Icon(AppIcons.reports),
                label: Text(tr('تقرير القيمة الشهري', 'Monthly value report')),
              ),
            ),
            Text(
              tr(
                'المراجعة لا تغيّر الأسعار أو الأرصدة. نفّذ القرار من شاشة التفاصيل.',
                'Reviews leave prices and balances unchanged. Take action on the details screen.',
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final s in OpportunityState.values)
                  ChoiceChip(
                    label: Text(status(s)),
                    selected: s == filter,
                    onSelected: (_) => setState(() => filter = s),
                  ),
              ],
            ),
          ],
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                tr(
                  'لا توجد فرص في هذه القائمة',
                  'No opportunities in this list',
                ),
              ),
            ),
          for (final item in widget.compact ? visible.take(3) : visible)
            card(item),
          if (widget.compact)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(AppIcons.profit),
                onPressed: () => _details(null),
                label: Text(
                  tr(
                    'كل الفرص والتقرير الشهري',
                    'All opportunities and monthly report',
                  ),
                ),
              ),
            ),
        ],
      ],
    );
    if (widget.compact) {
      return content;
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: content,
          ),
        ),
      ),
    );
  }
}

class _MonthlyReport extends StatefulWidget {
  const _MonthlyReport(this.scope);
  final CommercialScope scope;
  @override
  State<_MonthlyReport> createState() => _MonthlyReportState();
}

class _MonthlyReportState extends State<_MonthlyReport> {
  late final service = ValueSummaryService(widget.scope);
  List<ValueSummary> reports = [];
  bool busy = true;
  DateTime? current, month;
  String tr(String ar, String en) => context.tr(ar, en);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([DateTime? date]) async {
    setState(() {
      busy = true;
      reports = [];
    });
    try {
      final next = await service.summarize(month: date);
      month = DateTime.parse('${next.period}-01T00:00:00Z');
      current ??= month;
      reports = await service.history(next.period);
    } catch (_) {
      reports = [];
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget _numbers(ValueSummary report) {
    Widget metric(String title, int? minor, String note) => ListTile(
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            minor == null
                ? tr('غير متاح', 'Unavailable')
                : context.formatMoney(Money(minor)),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(note),
        ],
      ),
    );
    return Column(
      children: [
        metric(
          tr('صافي المبيعات المرتبطة', 'Net linked sales'),
          report.uniqueSalesMinor,
          tr(
            "بعد المرتجعات • ${report.data['invoices']} فاتورة دون تكرار",
            "After returns • ${report.data['invoices']} distinct invoices",
          ),
        ),
        metric(
          tr('تحصيلات الفواتير المرتبطة', 'Linked invoice collections'),
          report.collectionsMinor,
          tr(
            'صافي ما حُصّل خلال الشهر على كامل الفواتير المرتبطة، بما فيها الأصناف الأخرى.',
            'Net collected this month on the entire linked invoices, including other items.',
          ),
        ),
        if (report.data['source_stock'] == true)
          metric(
            tr('تكلفة المخزون الراكد', 'Slow inventory cost'),
            report.stockMinor,
            tr(
                  'لقطة وقت إعداد التقرير للشهر الحالي فقط',
                  'Snapshot at preparation for the current month only',
                ) +
                (report.data['estimated_stock'] == true
                    ? tr(' • تقديرية', ' • estimated')
                    : ''),
          ),
        if (report.data['source_demand'] == true)
          metric(
            tr('قيمة الطلبات التقديرية', 'Estimated demand'),
            report.estimateMinor,
            tr(
              "الأسعار المعروفة فقط • ${report.data['unknown_prices']} بدون سعر",
              "Known prices only • ${report.data['unknown_prices']} unpriced",
            ),
          ),
      ],
    );
  }

  String _version(ValueSummary r) =>
      "${tr('نسخة', 'Version')} ${r.version}  ·  ${r.createdAt.toLocal().toString().substring(0, 16)}";
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('تقرير القيمة الشهري', 'Monthly value report')),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (busy)
          const LinearProgressIndicator()
        else if (reports.isEmpty) ...[
          Text(
            tr(
              'لا يوجد مصدر متاح أو تعذر إعداد التقرير',
              'No accessible source or report unavailable',
            ),
          ),
          TextButton(
            onPressed: () => _load(),
            child: Text(tr('إعادة المحاولة', 'Retry')),
          ),
        ] else ...[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () =>
                    _load(DateTime.utc(month!.year, month!.month - 1)),
                child: Text(tr('السابق', 'Previous')),
              ),
              Text(
                reports.first.period,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              TextButton(
                onPressed: month == current
                    ? null
                    : () => _load(DateTime.utc(month!.year, month!.month + 1)),
                child: Text(tr('التالي', 'Next')),
              ),
              IconButton(
                tooltip: tr('تحديث', 'Refresh'),
                onPressed: () => _load(month),
                icon: const Icon(AppIcons.refresh),
              ),
            ],
          ),
          Text(_version(reports.first)),
          Card(child: _numbers(reports.first)),
          Text(
            tr(
              'ربط البيع بالإجراء لا يثبت أن الإجراء سبب البيع. لا تجمع الأقسام معًا.',
              'A link does not prove a sale was caused by the action. Keep these figures separate.',
            ),
          ),
          for (final r in reports.skip(1))
            ExpansionTile(title: Text(_version(r)), children: [_numbers(r)]),
        ],
      ],
    ),
  );
}
