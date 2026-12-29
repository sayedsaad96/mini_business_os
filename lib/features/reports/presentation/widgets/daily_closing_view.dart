import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../domain/models/daily_closing_summary.dart';
import 'report_kpi_card.dart';

class DailyClosingView extends StatelessWidget {
  final DailyClosingSummary summary;

  const DailyClosingView({super.key, required this.summary});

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
          // 1. Primary KPIs
          ReportKpiGrid(
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('صافي مبيعات اليوم', "Today's Net Sales"),
                  value: context.formatMoney(summary.netSales),
                  subtitle: context.tr(
                    'الإجمالي: ${context.formatMoney(summary.grossSales)}',
                    'Gross: ${context.formatMoney(summary.grossSales)}',
                  ),
                  icon: AppIcons.pointOfSale,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('عدد فواتير البيع', 'Sales Invoices Count'),
                  value: context.tr('${summary.salesCount} فاتورة', '${summary.salesCount} invoices'),
                  subtitle: context.tr(
                    'المتوسط عند الإصدار: ${context.formatMoney(summary.averageInvoiceValue)}',
                    'Avg at issue: ${context.formatMoney(summary.averageInvoiceValue)}',
                  ),
                  icon: AppIcons.sales,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('إجمالي المصروفات', 'Total Expenses'),
                  value: context.formatMoney(summary.totalExpenses),
                  subtitle: context.tr('${summary.expensesCount} سندات صرف', '${summary.expensesCount} vouchers'),
                  icon: AppIcons.debt,
                  accentColor: semantic.danger,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: summary.hasEstimatedCosts
                      ? context.tr('مجمل الربح التقديري', 'Estimated Gross Profit')
                      : context.tr('مجمل الربح', 'Gross Profit'),
                  value: context.formatMoney(summary.estimatedGrossProfit),
                  subtitle: context.tr(
                    'صافي بعد المصروفات: ${context.formatMoney(summary.netProfitAfterExpenses)}',
                    'Net after expenses: ${context.formatMoney(summary.netProfitAfterExpenses)}',
                  ),
                  icon: AppIcons.profit,
                  accentColor: semantic.info,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              context.tr(
                'صافي ضريبة المبيعات ${context.formatMoney(summary.netTax)}',
                'Net sales tax ${context.formatMoney(summary.netTax)}',
              ),
            ),
          ),
          if (summary.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                context.tr(
                  'تخفيضات أسعار البيع: ${context.formatMoney(summary.salePriceCredits)}',
                  'Sale price adjustments: ${context.formatMoney(summary.salePriceCredits)}',
                ),
              ),
            ),
          if (summary.salePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                context.tr(
                  'المبالغ المردودة من تصحيح الأسعار: ${context.formatMoney(summary.salePriceRefunds)}',
                  'Sale price adjustment refunds: ${context.formatMoney(summary.salePriceRefunds)}',
                ),
              ),
            ),
          if (summary.purchasePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                context.tr(
                  'المسترد من تصحيح أسعار الشراء: ${context.formatMoney(summary.purchasePriceRefunds)}',
                  'Purchase price adjustment refunds: ${context.formatMoney(summary.purchasePriceRefunds)}',
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),

          // 2. Payments Breakdown Card
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.wallet, color: semantic.textPrimary, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      context.tr('التحصيل ودفعات البيع', 'Collections & Sales Payments'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                _buildPaymentRow(
                  context,
                  context.tr('صافي التحصيل المؤكد', 'Net Confirmed Collections'),
                  context.formatMoney(summary.netCollections),
                  AppIcons.wallet,
                  semantic.success,
                ),
                const Divider(height: 20),
                _buildPaymentRow(context, context.tr('نقداً بالدرج', 'Cash in Drawer'), context.formatMoney(summary.cashSales), AppIcons.moneyIn, semantic.success),
                _buildPaymentRow(context, context.tr('بطاقات بنكية', 'Bank Cards'), context.formatMoney(summary.cardSales), AppIcons.credit, semantic.info),
                _buildPaymentRow(context, context.tr('إنستاباي', 'InstaPay'), context.formatMoney(summary.instaPaySales), AppIcons.bolt, semantic.warning),
                _buildPaymentRow(context, context.tr('محافظ إلكترونية (فودافون كاش)', 'E-Wallets (Vodafone Cash)'), context.formatMoney(summary.vodafoneCashSales), AppIcons.smartphone, semantic.danger),
                _buildPaymentRow(context, context.tr('مبيعات آجلة (على الحساب)', 'Credit Sales (On Account)'), context.formatMoney(summary.creditSales), AppIcons.history, semantic.textSecondary),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // 3. Cash Shifts & Drawer Reconciliation Card
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.inventory, color: semantic.textPrimary, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      context.tr('مطابقة الخزينة والورديات التشغيلية', 'Cash Drawer & Shift Reconciliation'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: _buildShiftBox(context, context.tr('عهدة البداية (افتتاح)', 'Opening Float'), context.formatMoney(summary.openingCash), semantic.innerTile, semantic.textPrimary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(context, context.tr('النقدية المتوقعة', 'Expected Cash'), context.formatMoney(summary.expectedCash), semantic.infoContainer, semantic.infoOnContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(context, context.tr('النقدية الفعلية', 'Actual Cash'), context.formatMoney(summary.actualCash), semantic.successContainer, semantic.successOnContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(
                        context,
                        context.tr('عجز / زيادة', 'Shortage / Overage'),
                        context.formatMoney(summary.cashVariance),
                        summary.cashVariance.isNegative
                            ? semantic.dangerContainer
                            : (summary.cashVariance.isPositive ? semantic.warningContainer : semantic.innerTile),
                        summary.cashVariance.isNegative
                            ? semantic.dangerOnContainer
                            : (summary.cashVariance.isPositive ? semantic.warningOnContainer : semantic.textPrimary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildPaymentRow(BuildContext context, String label, String amount, IconData icon, Color color) {
    final semantic = AppSemanticColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: semantic.textSecondary))),
          Text(
            amount,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              fontFeatures: AppTypography.tabularFigures,
              color: semantic.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShiftBox(BuildContext context, String title, String value, Color bgColor, Color textColor) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 11, color: semantic.textSecondary), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              fontFeatures: AppTypography.tabularFigures,
              color: textColor,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
