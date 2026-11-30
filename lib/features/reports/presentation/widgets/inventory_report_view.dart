import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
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
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final report = widget.report;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Inventory KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            childAspectRatio: isDesktop ? 2.2 : 1.5,
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: 'قيمة المخزون بسعر الشراء',
                  value: report.totalCostValue.formatted,
                  subtitle: report.hasEstimatedValuation
                      ? 'يتضمن أرصدة تحتاج مراجعة'
                      : 'رأس المال المقيّد (${report.totalUniqueProducts} صنف)',
                  icon: AppIcons.products,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: 'القيمة البيعية للمخزون',
                  value: report.totalRetailValue.formatted,
                  subtitle: 'إجمالي القيمة المتوقعة',
                  icon: AppIcons.store,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: 'هامش الربح المتوقع',
                  value: report.potentialGrossProfit.formatted,
                  subtitle: 'عند بيع المخزون بالكامل',
                  icon: AppIcons.profit,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: 'أصناف تحتاج إعادة طلب',
                  value: '${report.lowStockCount} صنف',
                  subtitle: report.outOfStockCount > 0
                      ? '${report.outOfStockCount} صنف نافد تماماً'
                      : 'لا توجد أصناف نافدة',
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcons.warning, color: semantic.warning, size: 20),
                        const SizedBox(width: AppSpacing.sm),
                        const Text(
                          'تنبيهات النواقص وإعادة الطلب',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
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
                        '${report.lowStockItems.length} تنبيه',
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
                            'المخزون في وضع صحي ممتاز!',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: semantic.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'لا توجد منتجات منخفضة عن حد إعادة الطلب',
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
                                label: Text('عرض المزيد (${remaining.toString()} متبقٍ)'),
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
                                    'سعر التكلفة: ${item.costPrice.formatted} • سعر البيع: ${item.retailPrice.formatted}',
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
                                        ? 'نافد'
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
                                  'حد الطلب: ${item.reorderLevel.toDisplayString()} ${item.unitName}',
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
