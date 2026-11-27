import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../domain/models/inventory_valuation_report.dart';
import 'report_kpi_card.dart';

class InventoryReportView extends StatelessWidget {
  final InventoryValuationReport report;

  const InventoryReportView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Inventory KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.2 : 1.5,
            children: [
              ReportKpiCard(
                title: 'قيمة المخزون بسعر الشراء',
                value: report.totalCostValue.formatted,
                subtitle: report.hasEstimatedValuation
                    ? 'يتضمن أرصدة تحتاج مراجعة'
                    : 'رأس المال المقيّد (${report.totalUniqueProducts} صنف)',
                icon: Icons.inventory_2_rounded,
                accentColor: AppTheme.slatePrimary,
              ),
              ReportKpiCard(
                title: 'القيمة البيعية للمخزون',
                value: report.totalRetailValue.formatted,
                subtitle: 'إجمالي القيمة المتوقعة',
                icon: Icons.storefront_rounded,
                accentColor: AppTheme.emeraldAction,
              ),
              ReportKpiCard(
                title: 'هامش الربح المتوقع',
                value: report.potentialGrossProfit.formatted,
                subtitle: 'عند بيع المخزون بالكامل',
                icon: Icons.trending_up_rounded,
                accentColor: const Color(0xFF0284C7),
              ),
              ReportKpiCard(
                title: 'أصناف تحتاج إعادة طلب',
                value: '${report.lowStockCount} صنف',
                subtitle: report.outOfStockCount > 0
                    ? '${report.outOfStockCount} صنف نافد تماماً'
                    : 'لا توجد أصناف نافدة',
                icon: Icons.warning_amber_rounded,
                accentColor: report.outOfStockCount > 0
                    ? AppTheme.roseDanger
                    : AppTheme.amberWarning,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Low Stock / Reorder Alerts Table Card
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.notification_important_rounded,
                              color: AppTheme.amberWarning, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'تنبيهات النواقص وإعادة الطلب',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${report.lowStockItems.length} تنبيه',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  if (report.lowStockItems.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.check_circle_outline_rounded,
                                color: AppTheme.emeraldAction, size: 40),
                            SizedBox(height: 8),
                            Text(
                              'المخزون في وضع صحي ممتاز!',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppTheme.slatePrimary,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'لا توجد منتجات منخفضة عن حد إعادة الطلب',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.slateSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: report.lowStockItems.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = report.lowStockItems[index];
                        final isOut = item.isOutOfStock;

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: isOut
                                      ? const Color(0xFFFEE2E2)
                                      : const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  isOut
                                      ? Icons.cancel_outlined
                                      : Icons.report_problem_outlined,
                                  color: isOut
                                      ? AppTheme.roseDanger
                                      : const Color(0xFFB45309),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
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
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.slateSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isOut
                                          ? AppTheme.roseDanger
                                          : const Color(0xFFFEF3C7),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isOut
                                          ? 'نافد'
                                          : '${item.currentStock.toDisplayString()} ${item.unitName}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isOut
                                            ? Colors.white
                                            : const Color(0xFF92400E),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'حد الطلب: ${item.reorderLevel.toDisplayString()} ${item.unitName}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: AppTheme.slateSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
