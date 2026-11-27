import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
import '../cubit/owner_pulse_cubit.dart';
import '../cubit/owner_pulse_state.dart';

class OwnerPulseView extends StatelessWidget {
  final VoidCallback? onTapDecisions;

  const OwnerPulseView({
    super.key,
    this.onTapDecisions,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
      builder: (context, state) {
        if (state.status == OwnerPulseStatus.initial ||
            (state.status == OwnerPulseStatus.loading && state.metrics == null)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (state.status == OwnerPulseStatus.error && state.metrics == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 64,
                    color: AppTheme.roseDanger,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    state.errorMessage ?? 'حدث خطأ أثناء تحميل بيانات نبض المالك',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () => context.read<OwnerPulseCubit>().refresh(),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          );
        }

        final metrics = state.metrics!;
        final pendingCount = metrics.branchSummaries.fold<int>(
          0,
          (sum, b) => sum + b.pendingApprovalsCount,
        );

        return RefreshIndicator(
          onRefresh: () => context.read<OwnerPulseCubit>().refresh(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Branch filter chips (if multiple branches or default view)
                if (metrics.branchSummaries.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 8.0),
                          child: ChoiceChip(
                            label: const Text('كل الفروع'),
                            selected: state.selectedBranchId == null,
                            onSelected: (selected) {
                              if (selected) {
                                context.read<OwnerPulseCubit>().selectBranch(null);
                              }
                            },
                          ),
                        ),
                        ...metrics.branchSummaries.map((b) {
                          return Padding(
                            padding: const EdgeInsets.only(left: 8.0),
                            child: ChoiceChip(
                              label: Text(b.branchName),
                              selected: state.selectedBranchId == b.branchId,
                              onSelected: (selected) {
                                context.read<OwnerPulseCubit>().selectBranch(
                                      selected ? b.branchId : null,
                                    );
                              },
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // 2. Alert Banner ("محتاج انتباهك") if any pending decisions
                if (pendingCount > 0) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.amberLight,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppTheme.amberWarning.withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.amberWarning.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            color: AppTheme.amberWarning,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'محتاج انتباهك',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.amberWarning,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$pendingCount قرارات بانتظار موافقتك',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.slatePrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (onTapDecisions != null)
                          TextButton(
                            onPressed: onTapDecisions,
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.amberWarning,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'عرض القرارات',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.arrow_forward_ios_rounded, size: 12),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // 3. Hero Card: Today's Sales (مبيعات اليوم)
                Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  color: AppTheme.slatePrimary,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'مبيعات اليوم',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white70,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${metrics.salesCountToday} فواتير بيع',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          Money(metrics.totalSalesToday).formatted,
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'المصروفات اليوم: ${Money(metrics.totalExpensesToday).formatted}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Merchant Language Metrics Cards (المقبوض، ليا، عليا، الخزينة والبنك)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth > 900;
                    final crossAxisCount = isWide ? 4 : 2;

                    return GridView.count(
                      crossAxisCount: crossAxisCount,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: isWide ? 1.4 : 1.25,
                      children: [
                        _buildMetricCard(
                          title: 'المقبوض',
                          subtitle: 'إجمالي التحصيل اليوم',
                          amount: metrics.totalCollectionsToday,
                          icon: Icons.payments_rounded,
                          accentColor: AppTheme.emeraldAction,
                        ),
                        _buildMetricCard(
                          title: 'ليا',
                          subtitle: 'مستحقات عند العملاء',
                          amount: metrics.totalReceivables,
                          icon: Icons.account_balance_wallet_rounded,
                          accentColor: const Color(0xFF0284C7),
                        ),
                        _buildMetricCard(
                          title: 'عليا',
                          subtitle: 'مستحقات للموردين',
                          amount: metrics.totalPayables,
                          icon: Icons.assignment_late_rounded,
                          accentColor: AppTheme.roseDanger,
                        ),
                        _buildMetricCard(
                          title: 'عهد الورديات',
                          subtitle: 'عهد افتتاح الورديات المفتوحة',
                          amount: metrics.totalCashInDrawers,
                          icon: Icons.account_balance_rounded,
                          accentColor: AppTheme.amberWarning,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String subtitle,
    required int amount,
    required IconData icon,
    required Color accentColor,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade200, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.slatePrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 18, color: accentColor),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Money(amount).formatted,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: accentColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
