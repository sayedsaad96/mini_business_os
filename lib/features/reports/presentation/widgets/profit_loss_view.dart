import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../domain/models/profit_loss_report.dart';
import 'report_kpi_card.dart';

class ProfitLossView extends StatelessWidget {
  final ProfitLossReport report;

  const ProfitLossView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isNetProfitable = !report.netProfit.isNegative && !report.netProfit.isZero;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: PageContainer(
        maxWidth: 1120,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 1. Profit Summary KPIs
          ReportKpiGrid(
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('صافي إيراد المبيعات', 'Net Sales Revenue'),
                  value: context.formatMoney(report.netSalesRevenue),
                  subtitle: context.tr('بعد الخصومات والمرتجعات، دون الضريبة', 'After discounts & returns, excl. tax'),
                  icon: AppIcons.pointOfSale,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('تكلفة البضاعة المباعة', 'Cost of Goods Sold'),
                  value: context.formatMoney(report.costOfGoodsSold),
                  subtitle: report.hasEstimatedCosts
                      ? context.tr('تتضمن تقديرًا لقيود قديمة', 'Includes estimates for legacy entries')
                      : context.tr('من تكلفة المخزون المسجّلة', 'From recorded inventory cost'),
                  icon: AppIcons.cart,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('مجمل الربح الهامشي', 'Gross Profit'),
                  value: context.formatMoney(report.grossProfit),
                  subtitle: context.tr(
                    'هامش: ${report.grossMarginPercent.toStringAsFixed(1)}%',
                    'Margin: ${report.grossMarginPercent.toStringAsFixed(1)}%',
                  ),
                  icon: AppIcons.profit,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: context.tr('صافي الربح النهائي', 'Net Profit'),
                  value: context.formatMoney(report.netProfit),
                  subtitle: context.tr(
                    'هامش صافي: ${report.netMarginPercent.toStringAsFixed(1)}%',
                    'Net margin: ${report.netMarginPercent.toStringAsFixed(1)}%',
                  ),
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
                    Flexible(
                      child: Text(
                        context.tr('قائمة الدخل المبسطة (الأرباح والخسائر)', 'Simplified Income Statement (P&L)'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),

                _buildWaterfallRow(
                  context,
                  label: context.tr('(+) صافي إيراد المبيعات', '(+) Net Sales Revenue'),
                  amount: report.netSalesRevenue,
                  isPositive: true,
                  isBold: true,
                ),
                Text(
                  context.tr(
                    'صافي ضريبة المبيعات ${context.formatMoney(report.netTax)}',
                    'Net sales tax ${context.formatMoney(report.netTax)}',
                  ),
                ),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: context.tr('(-) تكلفة البضاعة المباعة (سعر شراء السلع)', '(-) Cost of Goods Sold'),
                  amount: report.costOfGoodsSold,
                  isPositive: false,
                ),
                if (report.purchasePriceCostCredit.isPositive)
                  _buildWaterfallRow(
                    context,
                    label: context.tr('(+) تخفيض تكلفة البضاعة المباعة', '(+) Cost of Goods Sold Reduction'),
                    amount: report.purchasePriceCostCredit,
                    isPositive: true,
                  ),
                if (report.returnedPurchasePriceCostCredit.isPositive)
                  _buildWaterfallRow(
                    context,
                    label: context.tr('(-) تسوية تخفيض التكلفة للبضاعة المرتجعة', '(-) Returned Goods Cost Credit Adjustment'),
                    amount: report.returnedPurchasePriceCostCredit,
                    isPositive: false,
                  ),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: context.tr('(=) مجمل الربح', '(=) Gross Profit'),
                  amount: report.grossProfit,
                  isPositive: !report.grossProfit.isNegative,
                  isHighlighted: true,
                  isBold: true,
                ),
                const Divider(height: 16),

                _buildWaterfallRow(
                  context,
                  label: context.tr('(-) إجمالي المصروفات التشغيلية والنثرية', '(-) Total Operating Expenses'),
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
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isNetProfitable ? AppIcons.success : AppIcons.error,
                            color: isNetProfitable ? semantic.success : semantic.danger,
                            size: 22,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text(
                              context.tr('(=) صافي الربح / الخسارة الفعلي', '(=) Actual Net Profit / Loss'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isNetProfitable ? semantic.successOnContainer : semantic.dangerOnContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        context.formatMoney(report.netProfit),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          fontFeatures: AppTypography.tabularFigures,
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
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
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
          context.formatMoney(amount),
          style: TextStyle(
            fontSize: isHighlighted ? 14 : 13,
            fontWeight: FontWeight.w800,
            fontFeatures: AppTypography.tabularFigures,
            color: isHighlighted
                ? (isPositive ? semantic.success : semantic.danger)
                : semantic.textPrimary,
          ),
        ),
      ],
    );
  }
}
