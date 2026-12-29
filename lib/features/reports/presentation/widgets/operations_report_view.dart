import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/operations_activity_report.dart';
import 'report_kpi_card.dart';

class OperationsReportView extends StatelessWidget {
  const OperationsReportView({
    super.key,
    required this.report,
    this.canViewInventory = false,
    this.canViewParties = false,
    this.canManageShifts = false,
    this.canManageStaff = false,
    this.onNavigate,
  });

  final OperationsActivityReport report;
  final bool canViewInventory;
  final bool canViewParties;
  final bool canManageShifts;
  final bool canManageStaff;
  final Future<void> Function(String route)? onNavigate;

  Future<void> _open(BuildContext context, String route) async {
    final handler = onNavigate;
    if (handler != null) {
      await handler(route);
    } else {
      await context.push(route);
    }
  }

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
          ReportKpiGrid(
            children: [
              StaggeredEntrance(
                index: 0,
                child: ReportKpiCard(
                  title: context.tr('عمليات الجرد', 'Stock Counts'),
                  value: '${report.stockCountsCount}',
                  icon: AppIcons.inventory,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: context.tr('التالف والتسويات', 'Damaged & Adjustments'),
                  value: '${report.damagedCount + report.adjustmentsCount}',
                  subtitle: context.tr(
                    'تالف: ${report.damagedCount} • تسوية: ${report.adjustmentsCount}',
                    'Damaged: ${report.damagedCount} • Adj.: ${report.adjustmentsCount}',
                  ),
                  icon: AppIcons.warning,
                  accentColor: semantic.warning,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: context.tr('الورديات (مفتوحة/مغلقة)', 'Shifts (Open/Closed)'),
                  value: '${report.openShiftsCount} / ${report.closedShiftsCount}',
                  subtitle: context.tr(
                    'فارق الجرد: ${context.formatMoney(report.totalShiftVariance)}',
                    'Count variance: ${context.formatMoney(report.totalShiftVariance)}',
                  ),
                  icon: AppIcons.shifts,
                  accentColor: report.totalShiftVariance.isNegative
                      ? semantic.danger
                      : semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: context.tr('الموافقات المعلقة', 'Pending Approvals'),
                  value: '${report.pendingApprovalsCount}',
                  subtitle: context.tr(
                    'مقبولة: ${report.approvedApprovalsCount} • مرفوضة: ${report.rejectedApprovalsCount}',
                    'Approved: ${report.approvedApprovalsCount} • Rejected: ${report.rejectedApprovalsCount}',
                  ),
                  icon: AppIcons.audit,
                  accentColor: report.pendingApprovalsCount > 0
                      ? semantic.warning
                      : semantic.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _sectionCard(
            context,
            title: context.tr('حركة المخزون حسب النوع', 'Stock Movement by Type'),
            icon: AppIcons.inventory,
            actionLabel: canViewInventory ? context.tr('فتح المخزون', 'Open Inventory') : null,
            onAction: canViewInventory ? () => _open(context, '/inventory') : null,
            child: report.stockMovements.isEmpty
                ? EmptyStateView(
                    icon: AppIcons.inventory,
                    title: context.tr('لا توجد حركات مخزون في الفترة المحددة', 'No stock movements in the selected period'),
                  )
                : Column(
                    children: [
                      for (final m in report.stockMovements)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            m.localizedLabel(context.isEnglish),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(context.tr('عدد الحركات: ${m.count}', 'Movements: ${m.count}')),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                m.totalQuantity.toDisplayString(),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                context.formatMoney(m.totalValue),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _sectionCard(
            context,
            title: context.tr('أرصدة الحسابات والخزائن', 'Account & Cashbox Balances'),
            icon: AppIcons.treasury,
            actionLabel: canViewParties ? context.tr('إدارة الحسابات', 'Manage Accounts') : null,
            onAction: canViewParties ? () => _open(context, '/parties') : null,
            child: report.accounts.isEmpty
                ? EmptyStateView(
                    icon: AppIcons.treasury,
                    title: context.tr('لا توجد حسابات مالية مطابقة', 'No matching financial accounts'),
                  )
                : Column(
                    children: [
                      for (final acc in report.accounts)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            acc.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(acc.localizedType(context.isEnglish)),
                          trailing: Text(
                            context.formatMoney(acc.balance),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: acc.balance.isNegative
                                  ? semantic.danger
                                  : semantic.success,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _sectionCard(
            context,
            title: context.tr('حالة الشيكات', 'Cheque Status'),
            icon: AppIcons.cheques,
            actionLabel: canViewParties ? context.tr('إدارة الشيكات', 'Manage Cheques') : null,
            onAction: canViewParties ? () => _open(context, '/cheques') : null,
            child: report.cheques.isEmpty
                ? EmptyStateView(
                    icon: AppIcons.cheques,
                    title: context.tr('لا توجد شيكات مطابقة للمرشح', 'No cheques match the filter'),
                  )
                : Column(
                    children: [
                      for (final ch in report.cheques)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            ch.localizedStatus(context.isEnglish),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(context.tr('العدد: ${ch.count}', 'Count: ${ch.count}')),
                          trailing: Text(
                            context.formatMoney(ch.totalAmount),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
          ),
          if (canManageShifts || canManageStaff) ...[
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (canManageShifts)
                  OutlinedButton.icon(
                    onPressed: () => _open(context, '/shifts'),
                    icon: const Icon(AppIcons.shifts, size: 18),
                    label: Text(context.tr('سجل الورديات', 'Shift History')),
                  ),
                if (canManageStaff)
                  OutlinedButton.icon(
                    onPressed: () => _open(context, '/staff'),
                    icon: const Icon(AppIcons.audit, size: 18),
                    label: Text(context.tr('سجل الموافقات والموظفين', 'Approvals & Staff Log')),
                  ),
              ],
            ),
          ],
        ],
        ),
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Widget child,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: semantic.textPrimary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(onPressed: onAction, child: Text(actionLabel)),
            ],
          ),
          const Divider(height: 20),
          child,
        ],
      ),
    );
  }
}
