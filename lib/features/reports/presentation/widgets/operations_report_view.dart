import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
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
  });

  final OperationsActivityReport report;
  final bool canViewInventory;
  final bool canViewParties;
  final bool canManageShifts;
  final bool canManageStaff;

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  title: 'عمليات الجرد',
                  value: '${report.stockCountsCount}',
                  icon: AppIcons.inventory,
                  accentColor: semantic.info,
                ),
              ),
              StaggeredEntrance(
                index: 1,
                child: ReportKpiCard(
                  title: 'التالف والتسويات',
                  value: '${report.damagedCount + report.adjustmentsCount}',
                  subtitle:
                      'تالف: ${report.damagedCount} • تسوية: ${report.adjustmentsCount}',
                  icon: AppIcons.warning,
                  accentColor: semantic.warning,
                ),
              ),
              StaggeredEntrance(
                index: 2,
                child: ReportKpiCard(
                  title: 'الورديات (مفتوحة/مغلقة)',
                  value: '${report.openShiftsCount} / ${report.closedShiftsCount}',
                  subtitle: 'فارق الجرد: ${report.totalShiftVariance.formatted}',
                  icon: AppIcons.shifts,
                  accentColor: report.totalShiftVariance.isNegative
                      ? semantic.danger
                      : semantic.success,
                ),
              ),
              StaggeredEntrance(
                index: 3,
                child: ReportKpiCard(
                  title: 'الموافقات المعلقة',
                  value: '${report.pendingApprovalsCount}',
                  subtitle:
                      'مقبولة: ${report.approvedApprovalsCount} • مرفوضة: ${report.rejectedApprovalsCount}',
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
            title: 'حركة المخزون حسب النوع',
            icon: AppIcons.inventory,
            actionLabel: canViewInventory ? 'فتح المخزون' : null,
            onAction: canViewInventory ? () => context.push('/inventory') : null,
            child: report.stockMovements.isEmpty
                ? const EmptyStateView(
                    icon: AppIcons.inventory,
                    title: 'لا توجد حركات مخزون في الفترة المحددة',
                  )
                : Column(
                    children: [
                      for (final m in report.stockMovements)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            m.arabicLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text('عدد الحركات: ${m.count}'),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                m.totalQuantity.toDisplayString(),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                m.totalValue.formatted,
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
            title: 'أرصدة الحسابات والخزائن',
            icon: AppIcons.treasury,
            actionLabel: canViewParties ? 'إدارة الحسابات' : null,
            onAction: canViewParties ? () => context.push('/parties') : null,
            child: report.accounts.isEmpty
                ? const EmptyStateView(
                    icon: AppIcons.treasury,
                    title: 'لا توجد حسابات مالية مطابقة',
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
                          subtitle: Text(acc.arabicType),
                          trailing: Text(
                            acc.balance.formatted,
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
            title: 'حالة الشيكات',
            icon: AppIcons.cheques,
            actionLabel: canViewParties ? 'إدارة الشيكات' : null,
            onAction: canViewParties ? () => context.push('/cheques') : null,
            child: report.cheques.isEmpty
                ? const EmptyStateView(
                    icon: AppIcons.cheques,
                    title: 'لا توجد شيكات مطابقة للمرشح',
                  )
                : Column(
                    children: [
                      for (final ch in report.cheques)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            ch.arabicStatus,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text('العدد: ${ch.count}'),
                          trailing: Text(
                            ch.totalAmount.formatted,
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
                    onPressed: () => context.push('/shifts'),
                    icon: const Icon(AppIcons.shifts, size: 18),
                    label: const Text('سجل الورديات'),
                  ),
                if (canManageStaff)
                  OutlinedButton.icon(
                    onPressed: () => context.push('/staff'),
                    icon: const Icon(AppIcons.audit, size: 18),
                    label: const Text('سجل الموافقات والموظفين'),
                  ),
              ],
            ),
          ],
        ],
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
