import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/debts_aging_report.dart';
import 'report_kpi_card.dart';

class DebtsReportView extends StatelessWidget {
  final DebtsAgingReport report;
  final bool canOpenParty;
  final bool canRecordReceipt;
  final bool canRecordDisbursement;
  final bool canExportStatement;
  final void Function(DebtorPartyItem customer)? onOpenCustomer;
  final void Function(DebtorPartyItem supplier)? onOpenSupplier;
  final void Function(DebtorPartyItem customer)? onCollectCustomer;
  final void Function(DebtorPartyItem supplier)? onPaySupplier;
  final void Function(DebtorPartyItem customer)? onShareCustomerStatement;
  final void Function(DebtorPartyItem supplier)? onShareSupplierStatement;

  const DebtsReportView({
    super.key,
    required this.report,
    this.canOpenParty = false,
    this.canRecordReceipt = false,
    this.canRecordDisbursement = false,
    this.canExportStatement = false,
    this.onOpenCustomer,
    this.onOpenSupplier,
    this.onCollectCustomer,
    this.onPaySupplier,
    this.onShareCustomerStatement,
    this.onShareSupplierStatement,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final netDebtPosition =
        report.totalCustomerReceivables - report.totalSupplierPayables;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: PageContainer(
        maxWidth: 1120,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 1. Debts Summary KPIs
          ReportKpiGrid(
            desktopColumns: 3,
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('مستحقات على العملاء', 'Customer Receivables'),
                  value: context.formatMoney(report.totalCustomerReceivables),
                  icon: AppIcons.person,
                  accentColor: semantic.warning,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('التزامات للموردين', 'Supplier Payables'),
                  value: context.formatMoney(report.totalSupplierPayables),
                  icon: AppIcons.purchases,
                  accentColor: semantic.danger,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('صافي الرصيد للآجل', 'Net Credit Position'),
                  value: context.formatMoney(netDebtPosition),
                  subtitle: netDebtPosition.isNegative
                      ? context.tr('التزامات الموردين تفوق مستحقات العملاء', 'Payables exceed receivables')
                      : context.tr('مستحقات العملاء تغطي التزامات الموردين', 'Receivables cover payables'),
                  icon: AppIcons.treasury,
                  accentColor: netDebtPosition.isNegative ? semantic.danger : semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: context.tr('أرصدة دائنة للعملاء', 'Customer Credits'),
                  value: context.formatMoney(report.customerCredits),
                  icon: AppIcons.wallet,
                ),
              ),
              StaggeredEntrance(
                index: 4,
                child: ReportKpiCard(
                  title: context.tr('دفعات مقدّمة للموردين', 'Supplier Advances'),
                  value: context.formatMoney(report.supplierAdvances),
                  icon: AppIcons.credit,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // 2. Customer Receivables Aging Buckets
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.shifts, color: semantic.textPrimary, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      context.tr('أعمار ديون العملاء (مخاطر التحصيل)', 'Customer Receivables Aging'),
                      style: const TextStyle(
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
                        context,
                        title: context.tr('0 - 30 يوم', '0 - 30 days'),
                        subtitle: context.tr('مستحقة أو متأخرة', 'Due or overdue'),
                        amount: report.receivables0To30,
                        color: semantic.success,
                        backgroundColor: semantic.successContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _buildAgingBucketCard(
                        context,
                        title: context.tr('31 - 60 يوم', '31 - 60 days'),
                        subtitle: context.tr('ديون متأخرة', 'Overdue'),
                        amount: report.receivables31To60,
                        color: semantic.warning,
                        backgroundColor: semantic.warningContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _buildAgingBucketCard(
                        context,
                        title: context.tr('+60 يوم', '60+ days'),
                        subtitle: context.tr('ديون متأخرة', 'Overdue'),
                        amount: report.receivables60Plus,
                        color: semantic.danger,
                        backgroundColor: semantic.dangerContainer,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _balanceLine(
                  context,
                  context.tr('أقساط لم يحل موعدها', 'Not yet due installments'),
                  report.receivablesNotDue,
                ),
                _balanceLine(
                  context,
                  context.tr('ديون بلا موعد استحقاق مؤكد', 'Debts without verified due date'),
                  report.receivablesWithoutVerifiedDueDate,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // 3. Top Debtors & Creditors
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildCustomerDebtorsCard(context)),
                const SizedBox(width: AppSpacing.lg),
                Expanded(child: _buildSupplierCreditorsCard(context)),
              ],
            )
          else ...[
            _buildCustomerDebtorsCard(context),
            const SizedBox(height: AppSpacing.lg),
            _buildSupplierCreditorsCard(context),
          ],
        ],
        ),
      ),
    );
  }

  Widget _balanceLine(BuildContext context, String label, Money amount) {
    final semantic = AppSemanticColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(color: semantic.textSecondary))),
          const SizedBox(width: AppSpacing.sm),
          Text(
            context.formatMoney(amount),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: AppTypography.tabularFigures,
              color: semantic.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  String _contactAndActivity(BuildContext context, DebtorPartyItem party) => [
    party.phone ?? context.tr('بدون هاتف', 'No phone'),
    if (party.daysSinceLastTransaction case final days? when days >= 0)
      context.tr('آخر حركة منذ $days يوم', 'Last activity $days days ago'),
  ].join(' • ');

  Widget _buildAgingBucketCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Money amount,
    required Color color,
    required Color backgroundColor,
  }) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadius.sm),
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
            context.formatMoney(amount),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10,
              color: semantic.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerDebtorsCard(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.customers, color: semantic.textPrimary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Text(
                context.tr('أعلى العملاء مديونية', 'Top Debtor Customers'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const Divider(height: 20),
          if (report.topDebtorCustomers.isEmpty)
            EmptyStateView(
              icon: AppIcons.customers,
              title: context.tr('لا توجد ديون مستحقة على العملاء', 'No outstanding customer receivables'),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: report.topDebtorCustomers.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final customer = report.topDebtorCustomers[index];
                return Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: canOpenParty && onOpenCustomer != null
                          ? () => onOpenCustomer!(customer)
                          : null,
                      leading: CircleAvatar(
                        backgroundColor: semantic.warningContainer,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: semantic.warningOnContainer,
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
                        _contactAndActivity(context, customer),
                        style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                      ),
                      trailing: Text(
                        context.formatMoney(customer.balance),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: semantic.warning,
                        ),
                      ),
                    ),
                    if ((canRecordReceipt && onCollectCustomer != null) ||
                        (canExportStatement && onShareCustomerStatement != null))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Wrap(
                          spacing: 6,
                          children: [
                            if (canRecordReceipt && onCollectCustomer != null)
                              TextButton.icon(
                                onPressed: () => onCollectCustomer!(customer),
                                icon: const Icon(AppIcons.moneyIn, size: 16),
                                label: Text(context.tr('تحصيل', 'Collect')),
                              ),
                            if (canExportStatement &&
                                onShareCustomerStatement != null)
                              TextButton.icon(
                                onPressed: () =>
                                    onShareCustomerStatement!(customer),
                                icon: const Icon(AppIcons.share, size: 16),
                                label: Text(context.tr('كشف PDF', 'PDF Statement')),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildSupplierCreditorsCard(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.inventory, color: semantic.textPrimary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Text(
                context.tr('أعلى مستحقات الموردين', 'Top Creditor Suppliers'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const Divider(height: 20),
          if (report.topCreditorSuppliers.isEmpty)
            EmptyStateView(
              icon: AppIcons.suppliers,
              title: context.tr('لا توجد مستحقات مسجلة للموردين', 'No outstanding supplier payables'),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: report.topCreditorSuppliers.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final supplier = report.topCreditorSuppliers[index];
                return Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: canOpenParty && onOpenSupplier != null
                          ? () => onOpenSupplier!(supplier)
                          : null,
                      leading: CircleAvatar(
                        backgroundColor: semantic.dangerContainer,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: semantic.dangerOnContainer,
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
                        _contactAndActivity(context, supplier),
                        style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                      ),
                      trailing: Text(
                        context.formatMoney(supplier.balance),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: semantic.danger,
                        ),
                      ),
                    ),
                    if ((canRecordDisbursement && onPaySupplier != null) ||
                        (canExportStatement && onShareSupplierStatement != null))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Wrap(
                          spacing: 6,
                          children: [
                            if (canRecordDisbursement && onPaySupplier != null)
                              TextButton.icon(
                                onPressed: () => onPaySupplier!(supplier),
                                icon: const Icon(AppIcons.moneyOut, size: 16),
                                label: Text(context.tr('سداد', 'Pay')),
                              ),
                            if (canExportStatement &&
                                onShareSupplierStatement != null)
                              TextButton.icon(
                                onPressed: () =>
                                    onShareSupplierStatement!(supplier),
                                icon: const Icon(AppIcons.share, size: 16),
                                label: Text(context.tr('كشف PDF', 'PDF Statement')),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
