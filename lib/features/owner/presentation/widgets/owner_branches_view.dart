import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/branch_pulse_summary.dart';
import '../../domain/models/data_freshness.dart';

class OwnerBranchesView extends StatelessWidget {
  final List<BranchPulseSummary> branches;
  final ValueChanged<String>? onBranchSelected;

  const OwnerBranchesView({
    super.key,
    required this.branches,
    this.onBranchSelected,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    if (branches.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.store,
        title: strings.tr('لا توجد فروع مسجلة', 'No branches registered'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: branches.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final branch = branches[index];
        final isOnline = branch.isOnline;
        final freshness = branch.freshness;

        final tone = switch (freshness.state) {
          DataFreshnessState.local => AppTone.neutral,
          DataFreshnessState.offline => AppTone.danger,
          DataFreshnessState.incomplete => AppTone.danger,
          DataFreshnessState.stale => AppTone.warning,
          DataFreshnessState.live => AppTone.success,
        };
        final statusLabel = switch (freshness.state) {
          DataFreshnessState.local => strings.tr(
            'حالة الاتصال غير معروفة',
            'Connection status unknown',
          ),
          DataFreshnessState.offline => strings.tr('غير متصل', 'Offline'),
          DataFreshnessState.incomplete => strings.tr(
            'بيانات ناقصة',
            'Incomplete data',
          ),
          DataFreshnessState.stale => strings.tr('متأخر', 'Stale'),
          DataFreshnessState.live =>
            isOnline
                ? strings.tr('متصل', 'Online')
                : strings.tr('غير متصل', 'Offline'),
        };
        return AppCard(
          padding: const EdgeInsets.all(16),
          onTap: onBranchSelected != null
              ? () => onBranchSelected!(branch.branchId)
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Branch Name & Online Status
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: semantic.innerTile,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Icon(
                            AppIcons.store,
                            size: 20,
                            color: semantic.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            branch.branchName,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: semantic.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: StatusPill(
                      label: statusLabel,
                      tone: tone,
                      showDot: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (branch.isIncomplete)
                Text(
                  strings.tr(
                    'بانتظار أرقام مؤكدة من جهاز الفرع',
                    'Waiting for confirmed branch totals',
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.todaySales,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              strings.formatMoney(Money(branch.salesToday)),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                fontFeatures: AppTypography.tabularFigures,
                                color: semantic.textPrimary,
                              ),
                            ),
                            Text(
                              strings.tr(
                                '${branch.salesCountToday} فاتورة',
                                '${branch.salesCountToday} invoices',
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: semantic.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.tr('حالة الوردية', 'Shift Status'),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              branch.hasActiveShift
                                  ? strings.tr(
                                      'الوردية مفتوحة (${branch.activeCashierName ?? "كاشير"})',
                                      'Shift open (${branch.activeCashierName ?? "Cashier"})',
                                    )
                                  : strings.tr(
                                      'لا توجد وردية نشطة',
                                      'No active shift',
                                    ),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: branch.hasActiveShift
                                    ? semantic.success
                                    : semantic.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              if (freshness.state == DataFreshnessState.live &&
                  branch.demandRequests != null && branch.demandAvailable != null && branch.demandRecoveredMinor != null) ...[
                const SizedBox(height: 12),
                Text(strings.tr('الطلبات الفائتة (كل الفترات)', 'Missed demand (all time)'),
                    style: TextStyle(fontWeight: FontWeight.w700, color: semantic.textPrimary)),
                const SizedBox(height: 4),
                Text(strings.tr(
                  'الطلبات: ${branch.demandRequests} · متوفر الآن: ${branch.demandAvailable} · قيمة البيع المسترد: ${strings.formatMoney(Money(branch.demandRecoveredMinor!))}',
                  'Requests: ${branch.demandRequests} · Available now: ${branch.demandAvailable} · Recovered sales: ${strings.formatMoney(Money(branch.demandRecoveredMinor!))}',
                )),
              ],

              // Pending approvals warning
              if (branch.pendingApprovalsCount > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.warningContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: semantic.warning.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.pending, size: 16, color: semantic.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings.tr(
                            '${branch.pendingApprovalsCount} طلبات بانتظار الموافقة',
                            '${branch.pendingApprovalsCount} requests awaiting approval',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: semantic.warning,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      '${freshness.localizedLabel(strings.isEnglish)} • ${branch.businessTimeZone}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: semantic.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (branch.hasActiveShift)
                    Text(
                      strings.tr(
                        'نقدية متوقعة: ${strings.formatMoney(Money(branch.expectedDrawerCash))}',
                        'Expected cash: ${strings.formatMoney(Money(branch.expectedDrawerCash))}',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.textSecondary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
