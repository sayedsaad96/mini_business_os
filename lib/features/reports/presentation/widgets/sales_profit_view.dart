import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../domain/models/sales_report.dart';
import 'report_kpi_card.dart';

class SalesProfitView extends StatelessWidget {
  final SalesReport report;

  const SalesProfitView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Overview KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.2 : 1.5,
            children: [
              ReportKpiCard(
                title: 'صافي المبيعات',
                value: report.netSales.formatted,
                subtitle: 'الإجمالي: ${report.grossSales.formatted}',
                icon: Icons.trending_up_rounded,
                accentColor: AppTheme.emeraldAction,
              ),
              ReportKpiCard(
                title: 'إجمالي الخصومات',
                value: report.totalDiscounts.formatted,
                subtitle: 'عدد الفواتير: ${report.invoicesCount}',
                icon: Icons.discount_rounded,
                accentColor: AppTheme.amberWarning,
              ),
              ReportKpiCard(
                title: 'إجمالي المرتجعات',
                value: report.totalRefunds.formatted,
                subtitle: 'قيمة المستردات',
                icon: Icons.assignment_return_rounded,
                accentColor: AppTheme.roseDanger,
              ),
              ReportKpiCard(
                title: 'متوسط الفاتورة',
                value: report.averageInvoiceValue.formatted,
                subtitle: 'عند الإصدار',
                icon: Icons.analytics_rounded,
                accentColor: AppTheme.slatePrimary,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('صافي ضريبة المبيعات ${report.netTax.formatted}'),
          ),
          if (report.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('تخفيضات أسعار البيع: ${report.salePriceCredits.formatted}'),
            ),
          const SizedBox(height: 16),

          // 2. Top Selling Products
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
                  const Row(
                    children: [
                      Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 20),
                      SizedBox(width: 8),
                      Text(
                        'الأصناف الأكثر مبيعاً وتحقيقاً للإيرادات',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  if (report.topProducts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'لا توجد بيانات مبيعات مسجلة في هذه الفترة',
                          style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
                        ),
                      ),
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
                            backgroundColor: index < 3 ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9),
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: index < 3 ? const Color(0xFFB45309) : AppTheme.slateSecondary,
                              ),
                            ),
                          ),
                          title: Text(
                            item.productName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          subtitle: Text(
                            'الكمية: ${item.quantitySold.toDisplayString()} ${item.unitName} • الربح التقديري: ${item.estimatedProfit.formatted}',
                            style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                          ),
                          trailing: Text(
                            item.totalRevenue.formatted,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.emeraldAction),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Categories & Staff Performance
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Categories Share
              Expanded(
                child: Card(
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
                        const Row(
                          children: [
                            Icon(Icons.category_rounded, color: AppTheme.slatePrimary, size: 18),
                            SizedBox(width: 8),
                            Text('حسب التصنيف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                        const Divider(height: 16),
                        if (report.salesByCategory.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: Text('لا توجد مبيعات', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary))),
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
              ),
              const SizedBox(width: 12),

              // Staff Performance
              Expanded(
                child: Card(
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
                        const Row(
                          children: [
                            Icon(Icons.badge_rounded, color: AppTheme.slatePrimary, size: 18),
                            SizedBox(width: 8),
                            Text('أداء الكاشير', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                        const Divider(height: 16),
                        if (report.salesByStaff.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: Text('لا توجد مبيعات', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary))),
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
              ),
            ],
          ),
        ],
      ),
    );
  }
}
