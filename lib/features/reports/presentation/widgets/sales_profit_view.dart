import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/sales_report.dart';
import 'report_kpi_card.dart';

class SalesProfitView extends StatelessWidget {
  final SalesReport report;

  const SalesProfitView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Overview KPIs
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
                  title: 'صافي المبيعات',
                  value: report.netSales.formatted,
                  subtitle: 'الإجمالي: ${report.grossSales.formatted}',
                  icon: AppIcons.profit,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: 'إجمالي الخصومات',
                  value: report.totalDiscounts.formatted,
                  subtitle: 'عدد الفواتير: ${report.invoicesCount}',
                  icon: AppIcons.discount,
                  accentColor: semantic.warning,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: 'إجمالي المرتجعات',
                  value: report.totalRefunds.formatted,
                  subtitle: 'قيمة المستردات',
                  icon: AppIcons.returns,
                  accentColor: semantic.danger,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: 'متوسط الفاتورة',
                  value: report.averageInvoiceValue.formatted,
                  subtitle: 'عند الإصدار',
                  icon: AppIcons.reports,
                  accentColor: semantic.textPrimary,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text('صافي ضريبة المبيعات ${report.netTax.formatted}'),
          ),
          if (report.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text('تخفيضات أسعار البيع: ${report.salePriceCredits.formatted}'),
            ),
          const SizedBox(height: AppSpacing.lg),

          // 2. Top Selling Products
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.star, color: semantic.warning, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    const Text(
                      'الأصناف الأكثر مبيعاً وتحقيقاً للإيرادات',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                if (report.topProducts.isEmpty)
                  EmptyStateView(
                    icon: AppIcons.sales,
                    title: 'لا توجد بيانات مبيعات مسجلة في هذه الفترة',
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: report.topProducts.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = report.topProducts[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: index < 3 ? semantic.warningContainer : semantic.innerTile,
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: index < 3 ? semantic.warningOnContainer : semantic.textSecondary,
                            ),
                          ),
                        ),
                        title: Text(
                          item.productName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        subtitle: Text(
                          'الكمية: ${item.quantitySold.toDisplayString()} ${item.unitName} • الربح التقديري: ${item.estimatedProfit.formatted}',
                          style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                        ),
                        trailing: Text(
                          item.totalRevenue.formatted,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.success),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // 3. Categories & Staff Performance
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Categories Share
              Expanded(
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(AppIcons.category, color: semantic.textPrimary, size: 18),
                          const SizedBox(width: AppSpacing.sm),
                          const Text('حسب التصنيف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                      const Divider(height: 16),
                      if (report.salesByCategory.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Center(child: Text('لا توجد مبيعات', style: TextStyle(fontSize: 12, color: semantic.textSecondary))),
                        )
                      else
                        ...report.salesByCategory.map((c) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(c.categoryName, style: const TextStyle(fontSize: 12)),
                                  Text(c.totalRevenue.formatted, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                ],
                              ),
                            )),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),

              // Staff Performance
              Expanded(
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(AppIcons.badge, color: semantic.textPrimary, size: 18),
                          const SizedBox(width: AppSpacing.sm),
                          const Text('أداء الكاشير', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                      const Divider(height: 16),
                      if (report.salesByStaff.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Center(child: Text('لا توجد مبيعات', style: TextStyle(fontSize: 12, color: semantic.textSecondary))),
                        )
                      else
                        ...report.salesByStaff.map((s) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(s.staffName, style: const TextStyle(fontSize: 12)),
                                  Text(s.totalRevenue.formatted, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                ],
                              ),
                            )),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
