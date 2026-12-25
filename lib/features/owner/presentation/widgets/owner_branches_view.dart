import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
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
    if (branches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                AppIcons.store,
                size: 64,
                color: semantic.textFaint,
              ),
              const SizedBox(height: 16),
              Text(
                'لا توجد فروع مسجلة',
                style: TextStyle(
                  fontSize: 16,
                  color: semantic.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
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
          DataFreshnessState.local => 'حالة الاتصال غير معروفة',
          DataFreshnessState.offline => 'غير متصل',
          DataFreshnessState.incomplete => 'بيانات ناقصة',
          DataFreshnessState.stale => 'متأخر',
          DataFreshnessState.live => isOnline ? 'متصل' : 'غير متصل',
        };
        final (statusColor, statusContainer) = tone.resolveColors(context);
        return Card(
          elevation: 0,
          child: InkWell(
            onTap: onBranchSelected != null
                ? () => onBranchSelected!(branch.branchId)
                : null,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Padding(
              padding: const EdgeInsets.all(16),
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
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: semantic.innerTile,
                                borderRadius: BorderRadius.circular(10),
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
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: semantic.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Sales & Shift Info Row
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'مبيعات اليوم',
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              Money(branch.salesToday).formatted,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: semantic.textPrimary,
                              ),
                            ),
                            Text(
                              '${branch.salesCountToday} فاتورة',
                              style: TextStyle(
                                fontSize: 11,
                                color: semantic.textFaint,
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
                              'حالة الوردية',
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              branch.hasActiveShift
                                  ? 'الوردية مفتوحة (${branch.activeCashierName ?? "كاشير"})'
                                  : 'لا توجد وردية نشطة',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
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

                  // Pending approvals warning
                  if (branch.pendingApprovalsCount > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.warningContainer,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        border: Border.all(
                          color: semantic.warning.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.pending,
                            size: 16,
                            color: semantic.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${branch.pendingApprovalsCount} طلبات بانتظار الموافقة',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: semantic.warning,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${freshness.label} • ${branch.businessTimeZone}',
                          style: TextStyle(fontSize: 11, color: semantic.textFaint),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (branch.hasActiveShift)
                        Text(
                          'نقدية متوقعة: ${Money(branch.expectedDrawerCash).formatted}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: semantic.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
