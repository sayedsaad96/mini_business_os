import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/profit_loss_report.dart';
import 'report_kpi_card.dart';

class ProfitLossView extends StatelessWidget {
  final ProfitLossReport report;

  const ProfitLossView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final isNetProfitable = !report.netProfit.isNegative && !report.netProfit.isZero;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Profit Summary KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.2 : 1.5,
            children: [
              ReportKpiCard(
                title: 'صافي إيراد المبيعات',
                value: report.netSalesRevenue.formatted,
                subtitle: 'بعد الخصومات والمرتجعات، دون الضريبة',
                icon: Icons.point_of_sale_rounded,
                accentColor: AppTheme.slatePrimary,
              ),
              ReportKpiCard(
                title: 'تكلفة البضاعة المباعة (COGS)',
                value: report.costOfGoodsSold.formatted,
                subtitle: report.hasEstimatedCosts
                    ? 'تتضمن تقديرًا لقيود قديمة'
                    : 'من تكلفة المخزون المسجّلة',
                icon: Icons.shopping_basket_rounded,
                accentColor: const Color(0xFF6366F1),
              ),
              ReportKpiCard(
                title: 'مجمل الربح الهامشي',
                value: report.grossProfit.formatted,
                subtitle: 'هامش: ${report.grossMarginPercent.toStringAsFixed(1)}%',
                icon: Icons.trending_up_rounded,
                accentColor: AppTheme.emeraldAction,
              ),
              ReportKpiCard(
                title: 'صافي الربح النهائي',
                value: report.netProfit.formatted,
                subtitle: 'هامش صافي: ${report.netMarginPercent.toStringAsFixed(1)}%',
                icon: isNetProfitable
                    ? Icons.sentiment_very_satisfied_rounded
                    : Icons.sentiment_dissatisfied_rounded,
                accentColor: isNetProfitable
                    ? AppTheme.emeraldAction
                    : AppTheme.roseDanger,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Financial Waterfall / Income Statement Breakdown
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
                      Icon(Icons.receipt_rounded,
                          color: AppTheme.slatePrimary, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'قائمة الدخل المبسطة (الأرباح والخسائر)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ],
                  ),
                  const Divider(height: 20),

                  _buildWaterfallRow(
                    label: '(+) صافي إيراد المبيعات',
                    amount: report.netSalesRevenue,
                    isPositive: true,
                    isBold: true,
                  ),
                  Text('صافي ضريبة المبيعات ${report.netTax.formatted}'),
                  const Divider(height: 16),

                  _buildWaterfallRow(
                    label: '(-) تكلفة البضاعة المباعة (سعر شراء السلع)',
                    amount: report.costOfGoodsSold,
                    isPositive: false,
                  ),
                  if (report.purchasePriceCostCredit.isPositive)
                    _buildWaterfallRow(
                      label: '(+) تخفيض تكلفة البضاعة المباعة',
                      amount: report.purchasePriceCostCredit,
                      isPositive: true,
                    ),
                  if (report.returnedPurchasePriceCostCredit.isPositive)
                    _buildWaterfallRow(
                      label: '(-) تسوية تخفيض التكلفة للبضاعة المرتجعة',
                      amount: report.returnedPurchasePriceCostCredit,
                      isPositive: false,
                    ),
                  const Divider(height: 16),

                  _buildWaterfallRow(
                    label: '(=) مجمل الربح (Gross Profit)',
                    amount: report.grossProfit,
                    isPositive: !report.grossProfit.isNegative,
                    isHighlighted: true,
                    isBold: true,
                  ),
                  const Divider(height: 16),

                  _buildWaterfallRow(
                    label: '(-) إجمالي المصروفات التشغيلية والنثرية',
                    amount: report.operatingExpenses,
                    isPositive: false,
                  ),
                  const Divider(height: 16),

                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isNetProfitable
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isNetProfitable
                            ? AppTheme.emeraldAction.withValues(alpha: 0.3)
                            : AppTheme.roseDanger.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isNetProfitable
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              color: isNetProfitable
                                  ? AppTheme.emeraldAction
                                  : AppTheme.roseDanger,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '(=) صافي الربح / الخسارة الفعلي',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isNetProfitable
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF991B1B),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          report.netProfit.formatted,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isNetProfitable
                                ? const Color(0xFF065F46)
                                : const Color(0xFF991B1B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterfallRow({
    required String label,
    required Money amount,
    required bool isPositive,
    bool isHighlighted = false,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isHighlighted ? 13 : 12,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: isHighlighted ? AppTheme.slatePrimary : AppTheme.slateSecondary,
          ),
        ),
        Text(
          amount.formatted,
          style: TextStyle(
            fontSize: isHighlighted ? 14 : 13,
            fontWeight: FontWeight.bold,
            color: isHighlighted
                ? (isPositive ? AppTheme.emeraldAction : AppTheme.roseDanger)
                : AppTheme.slatePrimary,
          ),
        ),
      ],
    );
  }
}
