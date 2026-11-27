import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../domain/models/daily_closing_summary.dart';
import 'report_kpi_card.dart';

class DailyClosingView extends StatelessWidget {
  final DailyClosingSummary summary;

  const DailyClosingView({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Primary KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.2 : 1.5,
            children: [
              ReportKpiCard(
                title: 'صافي مبيعات اليوم',
                value: summary.netSales.formatted,
                subtitle: 'الإجمالي: ${summary.grossSales.formatted}',
                icon: Icons.point_of_sale_rounded,
                accentColor: AppTheme.emeraldAction,
              ),
              ReportKpiCard(
                title: 'عدد فواتير البيع',
                value: '${summary.salesCount} فاتورة',
                subtitle: 'المتوسط عند الإصدار: ${summary.averageInvoiceValue.formatted}',
                icon: Icons.receipt_long_rounded,
                accentColor: AppTheme.slatePrimary,
              ),
              ReportKpiCard(
                title: 'إجمالي المصروفات',
                value: summary.totalExpenses.formatted,
                subtitle: '${summary.expensesCount} سندات صرف',
                icon: Icons.money_off_rounded,
                accentColor: AppTheme.roseDanger,
              ),
              ReportKpiCard(
                title: summary.hasEstimatedCosts ? 'مجمل الربح التقديري' : 'مجمل الربح',
                value: summary.estimatedGrossProfit.formatted,
                subtitle: 'صافي بعد المصروفات: ${summary.netProfitAfterExpenses.formatted}',
                icon: Icons.trending_up_rounded,
                accentColor: const Color(0xFF0284C7),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('صافي ضريبة المبيعات ${summary.netTax.formatted}'),
          ),
          if (summary.salePriceCredits.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('تخفيضات أسعار البيع: ${summary.salePriceCredits.formatted}'),
            ),
          if (summary.salePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('المبالغ المردودة من تصحيح الأسعار: ${summary.salePriceRefunds.formatted}'),
            ),
          if (summary.purchasePriceRefunds.isPositive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('المسترد من تصحيح أسعار الشراء: ${summary.purchasePriceRefunds.formatted}'),
            ),
          const SizedBox(height: 16),

          // 2. Payments Breakdown Card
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
                      Icon(Icons.account_balance_wallet_rounded, color: AppTheme.slatePrimary, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'التحصيل ودفعات البيع',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  _buildPaymentRow(
                    'صافي التحصيل المؤكد',
                    summary.netCollections.formatted,
                    Icons.account_balance_wallet_outlined,
                    AppTheme.emeraldAction,
                  ),
                  const Divider(height: 20),
                  _buildPaymentRow('نقداً (كاش بالدرج)', summary.cashSales.formatted, Icons.payments_rounded, AppTheme.emeraldAction),
                  _buildPaymentRow('بطاقات بنكية (Visa/Mastercard)', summary.cardSales.formatted, Icons.credit_card_rounded, const Color(0xFF6366F1)),
                  _buildPaymentRow('إنستاباي (InstaPay)', summary.instaPaySales.formatted, Icons.bolt_rounded, const Color(0xFFD97706)),
                  _buildPaymentRow('محافظ إلكترونية (فودافون كاش)', summary.vodafoneCashSales.formatted, Icons.phone_android_rounded, const Color(0xFFDC2626)),
                  _buildPaymentRow('مبيعات آجلة (على الحساب)', summary.creditSales.formatted, Icons.history_rounded, AppTheme.slateSecondary),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Cash Shifts & Drawer Reconciliation Card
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
                      Icon(Icons.inventory_rounded, color: AppTheme.slatePrimary, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'مطابقة الخزينة والورديات التشغيلية',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _buildShiftBox('عهدة البداية (افتتاح)', summary.openingCash.formatted, Colors.grey.shade100, AppTheme.slatePrimary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildShiftBox('النقدية المتوقعة', summary.expectedCash.formatted, const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildShiftBox('النقدية الفعلية', summary.actualCash.formatted, const Color(0xFFECFDF5), AppTheme.emeraldAction),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildShiftBox(
                          'عجز / زيادة',
                          summary.cashVariance.formatted,
                          summary.cashVariance.isNegative
                              ? const Color(0xFFFFF1F2)
                              : (summary.cashVariance.isPositive ? const Color(0xFFFFFBEB) : const Color(0xFFF8FAFC)),
                          summary.cashVariance.isNegative
                              ? AppTheme.roseDanger
                              : (summary.cashVariance.isPositive ? AppTheme.amberWarning : AppTheme.slatePrimary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentRow(String label, String amount, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: AppTheme.slateSecondary))),
          Text(
            amount,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.slatePrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildShiftBox(String title, String value, Color bgColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textColor), overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
