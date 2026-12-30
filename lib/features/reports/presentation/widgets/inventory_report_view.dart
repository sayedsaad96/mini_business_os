import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../domain/models/inventory_valuation_report.dart';
import 'report_kpi_card.dart';

class InventoryReportView extends StatefulWidget {
  final InventoryValuationReport report;

  const InventoryReportView({super.key, required this.report});

  @override
  State<InventoryReportView> createState() => _InventoryReportViewState();
}

class _InventoryReportViewState extends State<InventoryReportView> {
  // The low-stock list is unbounded (every stale/out SKU); materialize it
  // progressively so large catalogs never build thousands of rows at once.
  static const int _pageSize = 30;
  int _visibleCount = _pageSize;

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final report = widget.report;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: PageContainer(
        maxWidth: 1120,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 1. Inventory KPIs
          ReportKpiGrid(
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('قيمة المخزون بسعر الشراء', 'Inventory Value at Cost'),
                  value: context.formatMoney(report.totalCostValue),
                  subtitle: report.hasEstimatedValuation
                      ? context.tr('يتضمن أرصدة تحتاج مراجعة', 'Includes balances needing review')
                      : context.tr(
                          'رأس المال المقيّد (${report.totalUniqueProducts} صنف)',
                          'Tied-up capital (${report.totalUniqueProducts} items)',
                        ),
                  icon: AppIcons.products,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('القيمة البيعية للمخزون', 'Inventory Retail Value'),
                  value: context.formatMoney(report.totalRetailValue),
                  subtitle: context.tr('إجمالي القيمة المتوقعة', 'Total expected value'),
                  icon: AppIcons.store,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('هامش الربح المتوقع', 'Potential Gross Profit'),
                  value: context.formatMoney(report.potentialGrossProfit),
                  subtitle: context.tr('عند بيع المخزون بالكامل', 'If all stock is sold'),
                  icon: AppIcons.profit,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: context.tr('أصناف تحتاج إعادة طلب', 'Items Needing Reorder'),
                  value: context.tr('${report.lowStockCount} صنف', '${report.lowStockCount} items'),
                  subtitle: report.outOfStockCount > 0
                      ? context.tr('${report.outOfStockCount} صنف نافد تماماً', '${report.outOfStockCount} out of stock')
                      : context.tr('لا توجد أصناف نافدة', 'No out-of-stock items'),
                  icon: AppIcons.warning,
                  accentColor: report.outOfStockCount > 0 ? semantic.danger : semantic.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // 2. Low Stock / Reorder Alerts Table Card
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.warning, color: semantic.warning, size: 20),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                          child: Text(
                            context.tr('تنبيهات النواقص وإعادة الطلب', 'Low Stock & Reorder Alerts'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: semantic.warningContainer,
                        borderRadius: AppRadius.pill,
                      ),
                      child: Text(
                        context.tr('${report.lowStockItems.length} تنبيه', '${report.lowStockItems.length} alerts'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: semantic.warningOnContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                if (report.lowStockItems.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(AppIcons.success, color: semantic.success, size: 40),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            context.tr('المخزون في وضع صحي ممتاز!', 'Inventory is healthy!'),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: semantic.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.tr('لا توجد منتجات منخفضة عن حد إعادة الطلب', 'No products are below reorder level'),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (context) {
                      final visibleItems = report.lowStockItems
                          .take(_visibleCount)
                          .toList(growable: false);
                      final remaining =
                          report.lowStockItems.length - visibleItems.length;

                      return Column(
                        children: [
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: visibleItems.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (context, index) =>
                                _buildLowStockRow(context, visibleItems[index]),
                          ),
                          if (remaining > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpacing.md),
                              child: OutlinedButton.icon(
                                onPressed: () => setState(() {
                                  _visibleCount += _pageSize;
                                }),
                                icon: const Icon(AppIcons.expand, size: 16),
                                label: Text(
                                  context.tr(
                                    'عرض المزيد (${remaining.toString()} متبقٍ)',
                                    'Show more (${remaining.toString()} remaining)',
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildLowStockRow(BuildContext context, LowStockAlertItem item) {
    final semantic = AppSemanticColors.of(context);
    final isOut = item.isOutOfStock;

    return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isOut ? semantic.dangerContainer : semantic.warningContainer,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Icon(
                                isOut ? AppIcons.error : AppIcons.warning,
                                color: isOut ? semantic.danger : semantic.warningOnContainer,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    context.tr(
                                      'سعر التكلفة: ${context.formatMoney(item.costPrice)} • سعر البيع: ${context.formatMoney(item.retailPrice)}',
                                      'Cost: ${context.formatMoney(item.costPrice)} • Retail: ${context.formatMoney(item.retailPrice)}',
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isOut ? semantic.danger : semantic.warningContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    isOut
                                        ? context.tr('نافد', 'Out of stock')
                                        : '${item.currentStock.toDisplayString()} ${item.unitName}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isOut ? semantic.dangerOnContainer : semantic.warningOnContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  context.tr(
                                    'حد الطلب: ${item.reorderLevel.toDisplayString()} ${item.unitName}',
                                    'Reorder: ${item.reorderLevel.toDisplayString()} ${item.unitName}',
                                  ),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
  }
}
