import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/owner_pulse_metrics.dart';
import '../cubit/owner_pulse_cubit.dart';
import '../cubit/owner_pulse_state.dart';

class OwnerPulseView extends StatelessWidget {
  final VoidCallback? onTapDecisions;

  final Widget? tools;
  final Widget? desktopDetails;
  const OwnerPulseView({
    super.key,
    this.onTapDecisions,
    this.tools,
    this.desktopDetails,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
      builder: (context, state) {
        if (state.status == OwnerPulseStatus.initial ||
            (state.status == OwnerPulseStatus.loading &&
                state.metrics == null)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (state.status == OwnerPulseStatus.error && state.metrics == null) {
          return ErrorStateView(
            message:
                state.errorMessage ??
                strings.tr(
                  'حدث خطأ أثناء تحميل بيانات نبض المالك',
                  'Error loading Owner Pulse data',
                ),
            onRetry: () => context.read<OwnerPulseCubit>().refresh(),
          );
        }

        final metrics = state.metrics!;
        final visible = metrics.branchSummaries.where(
          (b) =>
              state.selectedBranchId == null ||
              b.branchId == state.selectedBranchId,
        );
        final missing = visible
            .where((b) => b.isIncomplete || b.isStale)
            .toList();
        final pendingCount = visible.fold<int>(
          0,
          (sum, b) => sum + b.pendingApprovalsCount,
        );

        return RefreshIndicator(
          onRefresh: () => context.read<OwnerPulseCubit>().refresh(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Align(
              alignment: AlignmentDirectional.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?tools,
                    // 1. Branch filter chips (if multiple branches or default view)
                    if (metrics.branchSummaries.isNotEmpty) ...[
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 8.0,
                              ),
                              child: ChoiceChip(
                                label: Text(
                                  strings.tr('كل الفروع', 'All Branches'),
                                ),
                                selected: state.selectedBranchId == null,
                                onSelected: (selected) {
                                  if (selected) {
                                    context
                                        .read<OwnerPulseCubit>()
                                        .selectBranch(null);
                                  }
                                },
                              ),
                            ),
                            ...metrics.branchSummaries.map((b) {
                              return Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8.0,
                                ),
                                child: ChoiceChip(
                                  label: Text(b.branchName),
                                  selected:
                                      state.selectedBranchId == b.branchId,
                                  onSelected: (selected) {
                                    context
                                        .read<OwnerPulseCubit>()
                                        .selectBranch(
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
                    if (missing.isNotEmpty) ...[
                      Container(
                        key: const Key('stale-branches-warning'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: semantic.dangerContainer,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(
                            color: semantic.danger.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: semantic.danger.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                AppIcons.cloudOff,
                                color: semantic.danger,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                strings.tr(
                                  'بيانات قديمة أو ناقصة من: ${missing.map((b) => b.branchName).join('، ')}',
                                  'Stale or incomplete data from: ${missing.map((b) => b.branchName).join(', ')}',
                                ),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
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

                    if (visible.any((b) => b.isIncomplete))
                      Text(
                        strings.tr(
                          'لن تظهر الإجماليات حتى تصل أرقام كل الفروع المحددة.',
                          'Totals will appear once all selected branches report.',
                        ),
                      )
                    else ...[
                      // 3. Hero Card: Today's Sales (مبيعات اليوم)
                      _buildSalesHeroCard(context, metrics),
                      const SizedBox(height: 16),

                      // 4. Merchant Language Metrics Cards (المقبوض، ليا، عليا، الخزينة والبنك)
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final textScale = MediaQuery.textScalerOf(context).scale(1);
                          final crossAxisCount = constraints.maxWidth > 900
                              ? 4
                              : (constraints.maxWidth >= 380 && textScale <= 1.3 ? 2 : 1);
                          const gap = 12.0;
                          final tileWidth =
                              (constraints.maxWidth - (crossAxisCount - 1) * gap) /
                              crossAxisCount;

                          final cards = [
                            KpiCard(
                              label: strings.tr('المقبوض', 'Collected'),
                              value: strings.formatMoney(
                                Money(metrics.totalCollectionsToday),
                              ),
                              numericValue: metrics.totalCollectionsToday
                                  .toDouble(),
                              valueFormatter: (t) =>
                                  strings.formatMoney(Money(t.round())),
                              subtitle: strings.tr(
                                'إجمالي التحصيل اليوم',
                                'Total collections today',
                              ),
                              icon: AppIcons.credit,
                              accentTone: AppTone.success,
                            ),
                            KpiCard(
                              label: strings.tr('ليا', 'Receivables'),
                              value: strings.formatMoney(
                                Money(metrics.totalReceivables),
                              ),
                              numericValue: metrics.totalReceivables.toDouble(),
                              valueFormatter: (t) =>
                                  strings.formatMoney(Money(t.round())),
                              subtitle: strings.tr(
                                'مستحقات عند العملاء',
                                'Owed by customers',
                              ),
                              icon: AppIcons.wallet,
                              accentTone: AppTone.info,
                            ),
                            KpiCard(
                              label: strings.tr('عليا', 'Payables'),
                              value: strings.formatMoney(
                                Money(metrics.totalPayables),
                              ),
                              numericValue: metrics.totalPayables.toDouble(),
                              valueFormatter: (t) =>
                                  strings.formatMoney(Money(t.round())),
                              subtitle: strings.tr(
                                'مستحقات للموردين',
                                'Owed to suppliers',
                              ),
                              icon: AppIcons.purchases,
                              accentTone: AppTone.danger,
                            ),
                            KpiCard(
                              label: strings.tr(
                                'نقدية الأدراج المتوقعة',
                                'Expected Drawer Cash',
                              ),
                              value: strings.formatMoney(
                                Money(metrics.totalCashInDrawers),
                              ),
                              numericValue: metrics.totalCashInDrawers
                                  .toDouble(),
                              valueFormatter: (t) =>
                                  strings.formatMoney(Money(t.round())),
                              subtitle: strings.tr(
                                'الافتتاح + صافي حركات الدرج',
                                'Opening + net drawer movements',
                              ),
                              icon: AppIcons.treasury,
                              accentTone: AppTone.warning,
                            ),
                          ];

                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (var i = 0; i < cards.length; i++)
                                SizedBox(
                                  width: tileWidth,
                                  child: StaggeredEntrance(
                                    index: i + 1,
                                    child: cards[i],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      if (desktopDetails != null) ...[
                        const SizedBox(height: AppSpacing.lg),
                        desktopDetails!,
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAlertBanner(BuildContext context, int pendingCount) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final (accent, container) = AppTone.warning.resolveColors(context);
    final onContainer = AppTone.warning.resolveOnContainer(context);

    final actionButton = onTapDecisions == null
        ? null
        : TextButton(
            onPressed: onTapDecisions,
            style: TextButton.styleFrom(
              foregroundColor: onContainer,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.tr('عرض القرارات', 'View Decisions'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 4),
                const Icon(AppIcons.chevronForward, size: 14),
              ],
            ),
          );

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
        boxShadow: AppShadows.subtle(Theme.of(context).brightness),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final stackAction = constraints.maxWidth < 340 || textScale > 1.3;
          final header = Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(AppIcons.warning, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.tr('محتاج انتباهك', 'Needs Your Attention'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: onContainer,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.tr(
                        '$pendingCount قرارات بانتظار موافقتك',
                        '$pendingCount decisions awaiting approval',
                      ),
                      style: TextStyle(fontSize: 13, color: semantic.textPrimary),
                    ),
                  ],
                ),
              ),
              if (!stackAction && actionButton != null) actionButton,
            ],
          );

          if (!stackAction || actionButton == null) {
            return header;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: actionButton,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSalesHeroCard(BuildContext context, OwnerPulseMetrics metrics) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final strings = context.l10n;

    return StaggeredEntrance(
      index: 0,
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: dark
                ? const [Color(0xFF103F31), Color(0xFF0A2920)]
                : const [Color(0xFF0A7A5A), Color(0xFF065F46)],
          ),
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.08 : 0.14),
          ),
          boxShadow: AppShadows.elevated(Theme.of(context).brightness),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    strings.todaySales,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: AppRadius.pill,
                  ),
                  child: Text(
                    strings.tr(
                      '${metrics.salesCountToday} فواتير بيع',
                      '${metrics.salesCountToday} sale invoices',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              strings.formatMoney(Money(metrics.totalSalesToday)),
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                fontFeatures: AppTypography.tabularFigures,
              ),
            ),
            const SizedBox(height: 14),
            Divider(color: Colors.white.withValues(alpha: 0.16), height: 1),
            const SizedBox(height: 12),
            Text(
              strings.tr(
                'المصروفات اليوم: ${strings.formatMoney(Money(metrics.totalExpensesToday))}',
                "Today's expenses: ${strings.formatMoney(Money(metrics.totalExpensesToday))}",
              ),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.78),
                fontFeatures: AppTypography.tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
