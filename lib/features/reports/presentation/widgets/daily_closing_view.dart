import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../domain/models/daily_closing_summary.dart';
import 'report_kpi_card.dart';

class DailyClosingView extends StatelessWidget {
  final DailyClosingSummary summary;

  const DailyClosingView({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Primary KPIs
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
                  title: 'صافي مبيعات اليوم',
                  value: summary.netSales.formatted,
                  subtitle: 'الإجمالي: ${summary.grossSales.formatted}',
                  icon: AppIcons.pointOfSale,
                  accentColor: semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: 'عدد فواتير البيع',
                  value: '${summary.salesCount} فاتورة',
                  subtitle: 'المتوسط عند الإصدار: ${summary.averageInvoiceValue.formatted}',
                  icon: AppIcons.sales,
                  accentColor: semantic.textPrimary,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: 'إجمالي المصروفات',
                  value: summary.totalExpenses.formatted,
                  subtitle: '${summary.expensesCount} سندات صرف',
                  icon: AppIcons.debt,
                  accentColor: semantic.danger,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: summary.hasEstimatedCosts ? 'مجمل الربح التقديري' : 'مجمل الربح',
                  value: summary.estimatedGrossProfit.formatted,
                  subtitle: 'صافي بعد المصروفات: ${summary.netProfitAfterExpenses.formatted}',
                  icon: AppIcons.profit,
                  accentColor: semantic.info,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text('صافي ضريبة المبيعات ${summary.netTax.formatted}'),
          ),
          if (summary.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text('تخفيضات أسعار البيع: ${summary.salePriceCredits.formatted}'),
            ),
          if (summary.salePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text('المبالغ المردودة من تصحيح الأسعار: ${summary.salePriceRefunds.formatted}'),
            ),
          if (summary.purchasePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text('المسترد من تصحيح أسعار الشراء: ${summary.purchasePriceRefunds.formatted}'),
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
                    const Text(
                      'التحصيل ودفعات البيع',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                _buildPaymentRow(
                  context,
                  'صافي التحصيل المؤكد',
                  summary.netCollections.formatted,
                  AppIcons.wallet,
                  semantic.success,
                ),
                const Divider(height: 20),
                _buildPaymentRow(context, 'نقداً (كاش بالدرج)', summary.cashSales.formatted, AppIcons.moneyIn, semantic.success),
                _buildPaymentRow(context, 'بطاقات بنكية (Visa/Mastercard)', summary.cardSales.formatted, AppIcons.credit, semantic.info),
                _buildPaymentRow(context, 'إنستاباي (InstaPay)', summary.instaPaySales.formatted, AppIcons.bolt, semantic.warning),
                _buildPaymentRow(context, 'محافظ إلكترونية (فودافون كاش)', summary.vodafoneCashSales.formatted, AppIcons.smartphone, semantic.danger),
                _buildPaymentRow(context, 'مبيعات آجلة (على الحساب)', summary.creditSales.formatted, AppIcons.history, semantic.textSecondary),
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
                    const Text(
                      'مطابقة الخزينة والورديات التشغيلية',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: _buildShiftBox(context, 'عهدة البداية (افتتاح)', summary.openingCash.formatted, semantic.innerTile, semantic.textPrimary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(context, 'النقدية المتوقعة', summary.expectedCash.formatted, semantic.infoContainer, semantic.infoOnContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(context, 'النقدية الفعلية', summary.actualCash.formatted, semantic.successContainer, semantic.successOnContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildShiftBox(
                        context,
                        'عجز / زيادة',
                        summary.cashVariance.formatted,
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
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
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
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textColor), overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
