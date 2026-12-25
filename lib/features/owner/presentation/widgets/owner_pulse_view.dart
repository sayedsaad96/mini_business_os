import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../domain/models/owner_pulse_metrics.dart';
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
    final semantic = AppSemanticColors.of(context);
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
                  Icon(
                    AppIcons.cloudOff,
                    size: 64,
                    color: semantic.danger,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    state.errorMessage ?? 'حدث خطأ أثناء تحميل بيانات نبض المالك',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => context.read<OwnerPulseCubit>().refresh(),
                    icon: const Icon(AppIcons.refresh),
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

                // 2. Stale/incomplete branch freshness warning
                if (metrics.hasStaleOrIncompleteBranches) ...[
                  Container(
                    key: const Key('stale-branches-warning'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: semantic.dangerContainer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: semantic.danger.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.cloudOff, color: semantic.danger, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'بيانات قديمة أو ناقصة من: ${metrics.staleBranchNames.join('، ')}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: semantic.dangerOnContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // 3. Alert Banner ("محتاج انتباهك") if any pending decisions
                if (pendingCount > 0) ...[
                  _buildAlertBanner(context, pendingCount),
                ],

                // 3. Hero Card: Today's Sales (مبيعات اليوم)
                _buildSalesHeroCard(context, metrics),
                const SizedBox(height: 16),

                // 4. Merchant Language Metrics Cards (المقبوض، ليا، عليا، الخزينة والبنك)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth > 900;
                    final crossAxisCount = isWide ? 4 : 2;

                    final cards = [
                      KpiCard(
                        label: 'المقبوض',
                        value: Money(metrics.totalCollectionsToday).formatted,
                        numericValue: metrics.totalCollectionsToday.toDouble(),
                        valueFormatter: (t) => Money(t.round()).formatted,
                        subtitle: 'إجمالي التحصيل اليوم',
                        icon: AppIcons.credit,
                        accentTone: AppTone.success,
                      ),
                      KpiCard(
                        label: 'ليا',
                        value: Money(metrics.totalReceivables).formatted,
                        numericValue: metrics.totalReceivables.toDouble(),
                        valueFormatter: (t) => Money(t.round()).formatted,
                        subtitle: 'مستحقات عند العملاء',
                        icon: AppIcons.wallet,
                        accentTone: AppTone.info,
                      ),
                      KpiCard(
                        label: 'عليا',
                        value: Money(metrics.totalPayables).formatted,
                        numericValue: metrics.totalPayables.toDouble(),
                        valueFormatter: (t) => Money(t.round()).formatted,
                        subtitle: 'مستحقات للموردين',
                        icon: AppIcons.purchases,
                        accentTone: AppTone.danger,
                      ),
                      KpiCard(
                        label: 'نقدية الأدراج المتوقعة',
                        value: Money(metrics.totalCashInDrawers).formatted,
                        numericValue: metrics.totalCashInDrawers.toDouble(),
                        valueFormatter: (t) => Money(t.round()).formatted,
                        subtitle: 'الافتتاح + صافي حركات الدرج',
                        icon: AppIcons.treasury,
                        accentTone: AppTone.warning,
                      ),
                    ];

                    return GridView.count(
                      crossAxisCount: crossAxisCount,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: isWide ? 1.4 : 1.25,
                      children: [
                        for (var i = 0; i < cards.length; i++)
                          StaggeredEntrance(index: i + 1, child: cards[i]),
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

  Widget _buildAlertBanner(BuildContext context, int pendingCount) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.warning.resolveColors(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.4),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              AppIcons.warning,
              color: accent,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'محتاج انتباهك',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$pendingCount قرارات بانتظار موافقتك',
                  style: TextStyle(
                    fontSize: 13,
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (onTapDecisions != null)
            TextButton(
              onPressed: onTapDecisions,
              style: TextButton.styleFrom(
                foregroundColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'عرض القرارات',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 4),
                  Icon(AppIcons.chevronForward, size: 12),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSalesHeroCard(BuildContext context, OwnerPulseMetrics metrics) {
    final semantic = AppSemanticColors.of(context);

    return StaggeredEntrance(
      index: 0,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: semantic.successContainer,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(
            color: semantic.success.withValues(alpha: 0.35),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'مبيعات اليوم',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: semantic.successOnContainer.withValues(alpha: 0.75),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: semantic.successOnContainer.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${metrics.salesCountToday} فواتير بيع',
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.successOnContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              Money(metrics.totalSalesToday).formatted,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: semantic.successOnContainer,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'المصروفات اليوم: ${Money(metrics.totalExpensesToday).formatted}',
              style: TextStyle(
                fontSize: 12,
                color: semantic.successOnContainer.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
