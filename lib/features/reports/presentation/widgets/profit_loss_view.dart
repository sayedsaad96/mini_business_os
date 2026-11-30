import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../domain/models/profit_loss_report.dart';
import 'report_kpi_card.dart';

class ProfitLossView extends StatelessWidget {
  final ProfitLossReport report;

  const ProfitLossView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final isNetProfitable = !report.netProfit.isNegative && !report.netProfit.isZero;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Profit Summary KPIs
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
                  title: 'صافي إيراد المبيعات',
                  value: report.netSalesRevenue.formatted,
                  subtitle: 'بعد الخصومات والمرتجعات، دون الضريبة',
                  icon: AppIcons.pointOfSale,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: 'تكلفة البضاعة المباعة (COGS)',
                  value: report.costOfGoodsSold.formatted,
                  subtitle: report.hasEstimatedCosts
                      ? 'تتضمن تقديرًا لقيود قديمة'
                      : 'من تكلفة المخزون المسجّلة',
                  icon: AppIcons.cart,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: 'مجمل الربح الهامشي',
                  value: report.grossProfit.formatted,
                  subtitle: 'هامش: ${report.grossMarginPercent.toStringAsFixed(1)}%',
                  icon: AppIcons.profit,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: 'صافي الربح النهائي',
                  value: report.netProfit.formatted,
                  subtitle: 'هامش صافي: ${report.netMarginPercent.toStringAsFixed(1)}%',
                  icon: isNetProfitable ? AppIcons.sentimentHappy : AppIcons.sentimentSad,
                  accentColor: isNetProfitable ? semantic.success : semantic.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // 2. Financial Waterfall / Income Statement Breakdown
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.sales, color: semantic.textPrimary, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    const Text(
                      'قائمة الدخل المبسطة (الأرباح والخسائر)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),

                _buildWaterfallRow(
                  context,
                  label: '(+) صافي إيراد المبيعات',
                  amount: report.netSalesRevenue,
                  isPositive: true,
                  isBold: true,
                ),
                Text('صافي ضريبة المبيعات ${report.netTax.formatted}'),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: '(-) تكلفة البضاعة المباعة (سعر شراء السلع)',
                  amount: report.costOfGoodsSold,
                  isPositive: false,
                ),
                if (report.purchasePriceCostCredit.isPositive)
                  _buildWaterfallRow(
                    context,
                    label: '(+) تخفيض تكلفة البضاعة المباعة',
                    amount: report.purchasePriceCostCredit,
                    isPositive: true,
                  ),
                if (report.returnedPurchasePriceCostCredit.isPositive)
                  _buildWaterfallRow(
                    context,
                    label: '(-) تسوية تخفيض التكلفة للبضاعة المرتجعة',
                    amount: report.returnedPurchasePriceCostCredit,
                    isPositive: false,
                  ),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: '(=) مجمل الربح (Gross Profit)',
                  amount: report.grossProfit,
                  isPositive: !report.grossProfit.isNegative,
                  isHighlighted: true,
                  isBold: true,
                ),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: '(-) إجمالي المصروفات التشغيلية والنثرية',
                  amount: report.operatingExpenses,
                  isPositive: false,
                ),
                const Divider(height: 16),

                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: isNetProfitable ? semantic.successContainer : semantic.dangerContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: isNetProfitable
                          ? semantic.success.withValues(alpha: 0.3)
                          : semantic.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isNetProfitable ? AppIcons.success : AppIcons.error,
                            color: isNetProfitable ? semantic.success : semantic.danger,
                            size: 22,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            '(=) صافي الربح / الخسارة الفعلي',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isNetProfitable ? semantic.successOnContainer : semantic.dangerOnContainer,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        report.netProfit.formatted,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: isNetProfitable ? semantic.successOnContainer : semantic.dangerOnContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterfallRow(
    BuildContext context, {
    required String label,
    required Money amount,
    required bool isPositive,
    bool isHighlighted = false,
    bool isBold = false,
  }) {
    final semantic = AppSemanticColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isHighlighted ? 13 : 12,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: isHighlighted ? semantic.textPrimary : semantic.textSecondary,
          ),
        ),
        Text(
          amount.formatted,
          style: TextStyle(
            fontSize: isHighlighted ? 14 : 13,
            fontWeight: FontWeight.bold,
            color: isHighlighted
                ? (isPositive ? semantic.success : semantic.danger)
                : semantic.textPrimary,
          ),
        ),
      ],
    );
  }
}
