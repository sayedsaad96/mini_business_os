import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/debts_aging_report.dart';
import 'report_kpi_card.dart';

class DebtsReportView extends StatelessWidget {
  final DebtsAgingReport report;

  const DebtsReportView({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final netDebtPosition =
        report.totalCustomerReceivables - report.totalSupplierPayables;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Debts Summary KPIs
          GridView.count(
            crossAxisCount: isDesktop ? 3 : 1,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.5 : 2.0,
            children: [
              ReportKpiCard(
                title: 'مستحقات على العملاء (لنا بالخارج)',
                value: report.totalCustomerReceivables.formatted,
                icon: Icons.person_search_rounded,
                accentColor: AppTheme.amberWarning,
              ),
              ReportKpiCard(
                title: 'التزامات للموردين (علينا للموردين)',
                value: report.totalSupplierPayables.formatted,
                icon: Icons.local_shipping_rounded,
                accentColor: AppTheme.roseDanger,
              ),
              ReportKpiCard(
                title: 'صافي الرصيد النقدي للآجل',
                value: netDebtPosition.formatted,
                subtitle: netDebtPosition.isNegative
                    ? 'التزامات الموردين تفوق مستحقات العملاء'
                    : 'مستحقات العملاء تغطي التزامات الموردين',
                icon: Icons.account_balance_rounded,
                accentColor: netDebtPosition.isNegative
                    ? AppTheme.roseDanger
                    : AppTheme.emeraldAction,
              ),
              ReportKpiCard(
                title: 'أرصدة دائنة للعملاء',
                value: report.customerCredits.formatted,
                icon: Icons.account_balance_wallet_outlined,
              ),
              ReportKpiCard(
                title: 'دفعات مقدّمة للموردين',
                value: report.supplierAdvances.formatted,
                icon: Icons.payments_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Customer Receivables Aging Buckets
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
                      Icon(Icons.schedule_rounded,
                          color: AppTheme.slatePrimary, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'أعمار ديون العملاء (مخاطر التحصيل)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _buildAgingBucketCard(
                          title: '0 - 30 يوم',
                          subtitle: 'مستحقة أو متأخرة',
                          amount: report.receivables0To30,
                          color: AppTheme.emeraldAction,
                          backgroundColor: const Color(0xFFECFDF5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildAgingBucketCard(
                          title: '31 - 60 يوم',
                          subtitle: 'ديون متأخرة',
                          amount: report.receivables31To60,
                          color: const Color(0xFFD97706),
                          backgroundColor: const Color(0xFFFFFBEB),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildAgingBucketCard(
                          title: '+60 يوم',
                          subtitle: 'ديون متأخرة',
                          amount: report.receivables60Plus,
                          color: AppTheme.roseDanger,
                          backgroundColor: const Color(0xFFFEF2F2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _balanceLine('أقساط لم يحل موعدها', report.receivablesNotDue),
                  _balanceLine(
                    'ديون بلا موعد استحقاق مؤكد',
                    report.receivablesWithoutVerifiedDueDate,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Top Debtors & Creditors
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildCustomerDebtorsCard()),
                const SizedBox(width: 16),
                Expanded(child: _buildSupplierCreditorsCard()),
              ],
            )
          else ...[
            _buildCustomerDebtorsCard(),
            const SizedBox(height: 16),
            _buildSupplierCreditorsCard(),
          ],
        ],
      ),
    );
  }

  Widget _balanceLine(String label, Money amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Text(amount.formatted),
      ],
    ),
  );

  String _contactAndActivity(DebtorPartyItem party) => [
    party.phone ?? 'بدون هاتف',
    if (party.daysSinceLastTransaction case final days? when days >= 0)
      'آخر حركة منذ $days يوم',
  ].join(' • ');

  Widget _buildAgingBucketCard({
    required String title,
    required String subtitle,
    required Money amount,
    required Color color,
    required Color backgroundColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            amount.formatted,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 10,
              color: AppTheme.slateSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerDebtorsCard() {
    return Card(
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
                Icon(Icons.people_outline_rounded,
                    color: AppTheme.slatePrimary, size: 20),
                SizedBox(width: 8),
                Text(
                  'أعلى العملاء مديونية',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ],
            ),
            const Divider(height: 20),
            if (report.topDebtorCustomers.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'لا توجد ديون مستحقة على العملاء',
                    style: TextStyle(color: AppTheme.slateSecondary, fontSize: 12),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: report.topDebtorCustomers.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final customer = report.topDebtorCustomers[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFFEF3C7),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Color(0xFFB45309),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      customer.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: Text(
                      _contactAndActivity(customer),
                      style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                    ),
                    trailing: Text(
                      customer.balance.formatted,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppTheme.amberWarning,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSupplierCreditorsCard() {
    return Card(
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
                Icon(Icons.inventory_rounded,
                    color: AppTheme.slatePrimary, size: 20),
                SizedBox(width: 8),
                Text(
                  'أعلى مستحقات الموردين',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ],
            ),
            const Divider(height: 20),
            if (report.topCreditorSuppliers.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'لا توجد مستحقات مسجلة للموردين',
                    style: TextStyle(color: AppTheme.slateSecondary, fontSize: 12),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: report.topCreditorSuppliers.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final supplier = report.topCreditorSuppliers[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFFEE2E2),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: AppTheme.roseDanger,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      supplier.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: Text(
                      _contactAndActivity(supplier),
                      style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                    ),
                    trailing: Text(
                      supplier.balance.formatted,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppTheme.roseDanger,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
