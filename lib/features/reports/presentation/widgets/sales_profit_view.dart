import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/sales_report.dart';
import 'report_kpi_card.dart';

class SalesProfitView extends StatelessWidget {
  final SalesReport report;

  const SalesProfitView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: PageContainer(
        maxWidth: 1120,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 1. Overview KPIs
          ReportKpiGrid(
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('صافي المبيعات', 'Net Sales'),
                  value: context.formatMoney(report.netSales),
                  subtitle: context.tr(
                    'الإجمالي: ${context.formatMoney(report.grossSales)}',
                    'Gross: ${context.formatMoney(report.grossSales)}',
                  ),
                  icon: AppIcons.profit,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('إجمالي الخصومات', 'Total Discounts'),
                  value: context.formatMoney(report.totalDiscounts),
                  subtitle: context.tr(
                    'عدد الفواتير: ${report.invoicesCount}',
                    'Invoices: ${report.invoicesCount}',
                  ),
                  icon: AppIcons.discount,
                  accentColor: semantic.warning,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('إجمالي المرتجعات', 'Total Refunds'),
                  value: context.formatMoney(report.totalRefunds),
                  subtitle: context.tr('قيمة المستردات', 'Refunded value'),
                  icon: AppIcons.returns,
                  accentColor: semantic.danger,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: context.tr('متوسط الفاتورة', 'Average Invoice'),
                  value: context.formatMoney(report.averageInvoiceValue),
                  subtitle: context.tr('عند الإصدار', 'At issue'),
                  icon: AppIcons.reports,
                  accentColor: semantic.textPrimary,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              context.tr(
                'صافي ضريبة المبيعات ${context.formatMoney(report.netTax)}',
                'Net sales tax ${context.formatMoney(report.netTax)}',
              ),
            ),
          ),
          if (report.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                context.tr(
                  'تخفيضات أسعار البيع: ${context.formatMoney(report.salePriceCredits)}',
                  'Sale price adjustments: ${context.formatMoney(report.salePriceCredits)}',
                ),
              ),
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
                    Text(
                      context.tr('الأصناف الأكثر مبيعاً وتحقيقاً للإيرادات', 'Top Selling Products'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                if (report.topProducts.isEmpty)
                  EmptyStateView(
                    icon: AppIcons.sales,
                    title: context.tr('لا توجد بيانات مبيعات مسجلة في هذه الفترة', 'No sales recorded in this period'),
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
                          context.tr(
                            'الكمية: ${item.quantitySold.toDisplayString()} ${item.unitName} • الربح التقديري: ${context.formatMoney(item.estimatedProfit)}',
                            'Qty: ${item.quantitySold.toDisplayString()} ${item.unitName} • Est. profit: ${context.formatMoney(item.estimatedProfit)}',
                          ),
                          style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                        ),
                        trailing: Text(
                          context.formatMoney(item.totalRevenue),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            fontFeatures: AppTypography.tabularFigures,
                            color: semantic.success,
                          ),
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
                          Text(
                            context.tr('حسب التصنيف', 'By Category'),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      if (report.salesByCategory.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Center(
                            child: Text(
                              context.tr('لا توجد مبيعات', 'No sales'),
                              style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                            ),
                          ),
                        )
                      else
                        ...report.salesByCategory.map((c) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(c.categoryName, style: const TextStyle(fontSize: 12)),
                                  Text(context.formatMoney(c.totalRevenue), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, fontFeatures: AppTypography.tabularFigures)),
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
                          Text(
                            context.tr('أداء الكاشير', 'Cashier Performance'),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      if (report.salesByStaff.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Center(
                            child: Text(
                              context.tr('لا توجد مبيعات', 'No sales'),
                              style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                            ),
                          ),
                        )
                      else
                        ...report.salesByStaff.map((s) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(s.staffName, style: const TextStyle(fontSize: 12)),
                                  Text(context.formatMoney(s.totalRevenue), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, fontFeatures: AppTypography.tabularFigures)),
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
      ),
    );
  }
}
