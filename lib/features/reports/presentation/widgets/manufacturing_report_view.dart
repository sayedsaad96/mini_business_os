import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../manufacturing/domain/models/work_order.dart';
import '../../domain/models/manufacturing_report.dart';

class ManufacturingReportView extends StatelessWidget {
  const ManufacturingReportView({
    super.key,
    required this.report,
    this.onOpenOrder,
  });

  final ManufacturingReport report;
  final ValueChanged<String>? onOpenOrder;

  AppTone _statusTone(WorkOrderStatus status) => switch (status) {
    WorkOrderStatus.draft => AppTone.neutral,
    WorkOrderStatus.inProgress => AppTone.info,
    WorkOrderStatus.completed => AppTone.success,
    WorkOrderStatus.cancelled => AppTone.danger,
  };

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isEnglish = context.isEnglish;

    final kpiCards = [
      KpiCard(
        label: context.tr('إجمالي تكلفة الإنتاج', 'Total Production Cost'),
        value: context.formatMoney(report.totalProductionCost),
        icon: AppIcons.calculate,
        accentTone: AppTone.info,
        emphasized: true,
      ),
      KpiCard(
        label: context.tr('تكلفة الخامات', 'Materials Cost'),
        value: context.formatMoney(report.totalMaterialCost),
        icon: AppIcons.inventory,
        accentTone: AppTone.warning,
      ),
      KpiCard(
        label: context.tr('التكاليف الصناعية', 'Overhead Cost'),
        value: context.formatMoney(report.totalOverheadCost),
        icon: AppIcons.expenses,
        accentTone: AppTone.danger,
      ),
      KpiCard(
        label: context.tr('تحت التشغيل (WIP)', 'Work in Progress (WIP)'),
        value: context.formatMoney(report.wipInventoryValue),
        icon: AppIcons.pending,
        accentTone: AppTone.info,
      ),
      KpiCard(
        label: context.tr('نسبة الجودة', 'Yield %'),
        value: '${report.overallYieldPercent.toStringAsFixed(1)}%',
        subtitle: report.ordersWithScrapCount > 0
            ? context.tr(
                '${report.ordersWithScrapCount} أوامر بها هالك',
                '${report.ordersWithScrapCount} orders with scrap',
              )
            : null,
        icon: AppIcons.success,
        accentTone: report.ordersWithScrapCount > 0
            ? AppTone.warning
            : AppTone.success,
      ),
      KpiCard(
        label: context.tr('أوامر التشغيل', 'Work Orders'),
        value: '${report.totalOrdersCount}',
        subtitle: context.tr(
          'مكتمل: ${report.completedOrdersCount} • جاري: ${report.inProgressOrdersCount} • مسودة: ${report.draftOrdersCount}',
          'Done: ${report.completedOrdersCount} • Active: ${report.inProgressOrdersCount} • Draft: ${report.draftOrdersCount}',
        ),
        icon: AppIcons.products,
        accentTone: AppTone.neutral,
      ),
    ];

    return PageContainer(
      maxWidth: 1080,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 3
                  : (constraints.maxWidth >= 520 ? 2 : 1);
              const gap = 12.0;
              final tileWidth =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final card in kpiCards)
                    SizedBox(width: tileWidth, child: card),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          if (report.orders.isEmpty && report.wipInventoryValue.isZero)
            AppCard(
              padding: const EdgeInsets.all(24),
              child: EmptyStateView(
                icon: AppIcons.products,
                title: context.tr(
                  'لا توجد أوامر تشغيل خلال هذه الفترة',
                  'No work orders recorded in this period',
                ),
              ),
            )
          else ...[
            Text(
              context.tr('أوامر التشغيل خلال الفترة', 'Work Orders in Period'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            for (final order in report.orders) ...[
              AppCard(
                key: Key('mfg-report-order-${order.orderId}'),
                onTap: onOpenOrder == null
                    ? null
                    : () => onOpenOrder!(order.orderId),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${order.orderNumber} • ${order.outputProductName}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                        StatusPill(
                          label: order.status.localizedName(isEnglish),
                          tone: _statusTone(order.status),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          context.tr(
                            'المخطط: ${order.plannedQuantity.toDisplayString()} ${order.unitSymbol}',
                            'Planned: ${order.plannedQuantity.toDisplayString()} ${order.unitSymbol}',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (order.producedQuantity.isPositive)
                          Text(
                            context.tr(
                              'المنتج: ${order.producedQuantity.toDisplayString()} ${order.unitSymbol}',
                              'Produced: ${order.producedQuantity.toDisplayString()} ${order.unitSymbol}',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (order.scrapQuantity.isPositive)
                          Text(
                            context.tr(
                              'الهالك: ${order.scrapQuantity.toDisplayString()} ${order.unitSymbol}',
                              'Scrap: ${order.scrapQuantity.toDisplayString()} ${order.unitSymbol}',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        Text(
                          context.tr(
                            'الإجمالي: ${context.formatMoney(order.totalCost)}',
                            'Total: ${context.formatMoney(order.totalCost)}',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTypography.tabularFigures,
                          ),
                        ),
                        if (order.unitCost.isPositive)
                          Text(
                            context.tr(
                              'الوحدة: ${context.formatMoney(order.unitCost)}',
                              'Unit: ${context.formatMoney(order.unitCost)}',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: semantic.info,
                              fontFeatures: AppTypography.tabularFigures,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (report.topMaterialsConsumed.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                context.tr('أكثر الخامات استهلاكاً', 'Top Consumed Materials'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 8),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    for (var i = 0; i < report.topMaterialsConsumed.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: semantic.gridDivider),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  report.topMaterialsConsumed[i].materialProductName,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '${report.topMaterialsConsumed[i].netConsumedQuantity.toDisplayString()} ${report.topMaterialsConsumed[i].unitSymbol}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            context.formatMoney(
                              report.topMaterialsConsumed[i].totalCost,
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontFeatures: AppTypography.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (report.overheadBreakdown.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'توزيع التكاليف الصناعية',
                  'Overhead Cost Breakdown',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 8),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    for (var i = 0; i < report.overheadBreakdown.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: semantic.gridDivider),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${report.overheadBreakdown[i].costType.localizedName(isEnglish)} (${report.overheadBreakdown[i].count})',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          Text(
                            context.formatMoney(
                              report.overheadBreakdown[i].totalAmount,
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontFeatures: AppTypography.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
