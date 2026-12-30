import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/decision_item.dart';
import '../cubit/decision_inbox_cubit.dart';
import '../cubit/decision_inbox_state.dart';
import 'owner_pin_confirm_dialog.dart';

class DecisionInboxView extends StatefulWidget {
  const DecisionInboxView({super.key});

  @override
  State<DecisionInboxView> createState() => _DecisionInboxViewState();
}

class _DecisionInboxViewState extends State<DecisionInboxView> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _handleApprove(BuildContext context, DecisionItem item) async {
    final cubit = context.read<DecisionInboxCubit>();
    if (item.isSensitive) {
      final strings = context.l10n;
      final pin = await showOwnerPinConfirmDialog(
        context,
        title: strings.tr('تأكيد برمز المالك', 'Confirm with Owner PIN'),
        prompt: strings.tr(
          'يتطلب هذا الإجراء إدخال رمز المالك لتأكيد الموافقة',
          'This action requires the owner PIN to confirm approval',
        ),
      );
      if (pin != null) {
        await cubit.approve(item.id, pin: pin);
      }
    } else {
      await cubit.approve(item.id);
    }
  }

  Future<void> _handleReject(BuildContext context, DecisionItem item) async {
    final cubit = context.read<DecisionInboxCubit>();
    final reasonController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.l10n;
        return AlertDialog(
          title: Text(
            strings.tr('سبب الرفض', 'Rejection Reason'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.tr(
                  'يرجى توضيح سبب رفض الطلب للكاشير:',
                  'Please explain the reason for rejecting this request:',
                ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  hintText: strings.tr(
                    'اكتب سبب الرفض هنا...',
                    'Enter rejection reason here...',
                  ),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () {
                if (reasonController.text.trim().isNotEmpty) {
                  Navigator.of(dialogContext).pop(true);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppSemanticColors.of(dialogContext).danger,
                foregroundColor:
                    AppSemanticColors.of(dialogContext).dangerContainer,
              ),
              child: Text(strings.tr('تأكيد الرفض', 'Confirm Rejection')),
            ),
          ],
        );
      },
    );

    if (confirmed == true && reasonController.text.trim().isNotEmpty) {
      await cubit.reject(item.id, reason: reasonController.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return BlocConsumer<DecisionInboxCubit, DecisionInboxState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
      },
      builder: (context, state) {
        if (state.status == DecisionInboxStatus.loading &&
            state.pendingDecisions.isEmpty &&
            state.resolvedDecisions.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }

        return Column(
          children: [
            Container(
              color: semantic.cardBackground,
              child: Row(
                children: [
                  Expanded(
                    child: TabBar(
                      controller: _tabController,
                      tabs: [
                        Tab(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  strings.tr(
                                    'بانتظار القرار',
                                    'Pending Decision',
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (state.pendingDecisions.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: semantic.warning,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${state.pendingDecisions.length}',
                                    style: TextStyle(
                                      color: semantic.warningContainer,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Tab(text: strings.tr('سجل القرارات', 'Decision Log')),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('refresh_decisions_btn'),
                    tooltip: strings.tr('تحديث الطلبات', 'Refresh requests'),
                    onPressed: () =>
                        context.read<DecisionInboxCubit>().loadDecisions(),
                    icon: const Icon(AppIcons.refresh, size: 20),
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // Tab 1: Pending decisions
                  _buildPendingTab(context, state),

                  // Tab 2: Resolved decisions
                  _buildResolvedTab(context, state),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPendingTab(BuildContext context, DecisionInboxState state) {
    final strings = context.l10n;
    final items = state.pendingDecisions;
    Future<void> onRefresh() =>
        context.read<DecisionInboxCubit>().loadDecisions();

    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: EmptyStateView(
                icon: AppIcons.success,
                tone: AppTone.success,
                title: strings.tr('لا توجد قرارات معلقة', 'No pending decisions'),
                hint: strings.tr(
                  'كل طلبات الفروع تم البت فيها بنجاح',
                  'All branch requests have been resolved',
                ),
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          final isLoading = state.actionLoadingId == item.id;
          return _buildDecisionCard(context, item, isPending: true, isLoading: isLoading);
        },
      ),
    );
  }

  Widget _buildResolvedTab(BuildContext context, DecisionInboxState state) {
    final strings = context.l10n;
    final items = state.resolvedDecisions;
    Future<void> onRefresh() =>
        context.read<DecisionInboxCubit>().loadDecisions();

    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: EmptyStateView(
                icon: AppIcons.history,
                title: strings.tr('لا توجد قرارات سابقة', 'No previous decisions'),
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          return _buildDecisionCard(context, item, isPending: false);
        },
      ),
    );
  }

  Widget _buildDecisionCard(
    BuildContext context,
    DecisionItem item, {
    required bool isPending,
    bool isLoading = false,
  }) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final categoryTone = _getCategoryTone(item.category);
    final categoryLabel = _getCategoryLabel(strings, item.category);

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Category & Sensitive / Status Pill
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              StatusPill(
                label: categoryLabel,
                tone: categoryTone,
              ),
              if (item.isSensitive && isPending)
                StatusPill(
                  label: strings.tr(
                    'يتطلب رمز المالك',
                    'Owner PIN Required',
                  ),
                  tone: AppTone.warning,
                  icon: AppIcons.lock,
                ),
              if (!isPending) ...[
                if (item.isEmergencyOverride)
                  StatusPill(
                    label: strings.tr('تجاوز طارئ', 'Emergency Override'),
                    tone: AppTone.warning,
                  ),
                Builder(
                  builder: (context) {
                    final (label, tone) = switch (item.status) {
                      DecisionStatus.approved => (
                        strings.tr('تمت الموافقة', 'Approved'),
                        AppTone.success,
                      ),
                      DecisionStatus.consumed => (
                        strings.tr('مستهلكة', 'Consumed'),
                        AppTone.info,
                      ),
                      DecisionStatus.rejected => (
                        strings.tr('تم الرفض', 'Rejected'),
                        AppTone.danger,
                      ),
                      DecisionStatus.expired => (
                        strings.tr('منتهية الصلاحية', 'Expired'),
                        AppTone.warning,
                      ),
                      DecisionStatus.cancelled => (
                        strings.tr('ملغاة', 'Cancelled'),
                        AppTone.neutral,
                      ),
                      DecisionStatus.pending => (
                        strings.tr('بانتظار القرار', 'Pending'),
                        AppTone.warning,
                      ),
                    };
                    return StatusPill(label: label, tone: tone, showDot: true);
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // Title & Description
          Text(
            item.title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: semantic.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.description,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: semantic.textSecondary,
            ),
          ),
          const SizedBox(height: 12),

          // Requester and Branch details
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(AppIcons.person, size: 15, color: semantic.textFaint),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        item.requesterName,
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Icon(AppIcons.store, size: 15, color: semantic.textFaint),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        item.branchName,
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.requestedValue > 0) ...[
                const SizedBox(width: 8),
                Text(
                  strings.formatMoney(Money(item.requestedValue)),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    fontFeatures: AppTypography.tabularFigures,
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ],
          ),

          // Resolution metadata and reason for resolved items
          if (!isPending &&
              ((item.resolvedBy != null && item.resolvedBy!.isNotEmpty) ||
                  (item.resolutionNote != null &&
                      item.resolutionNote!.isNotEmpty))) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: semantic.innerTile,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.resolvedBy != null && item.resolvedBy!.isNotEmpty)
                    Text(
                      strings.tr(
                        'بواسطة: ${item.resolvedBy!}',
                        'By: ${item.resolvedBy!}',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: semantic.textSecondary,
                      ),
                    ),
                  if (item.resolutionNote != null &&
                      item.resolutionNote!.isNotEmpty)
                    Text(
                      strings.tr(
                        'ملاحظة: ${item.resolutionNote!}',
                        'Note: ${item.resolutionNote!}',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],

          // Action Buttons for Pending items
          if (isPending) ...[
            const SizedBox(height: 16),
            if (isLoading)
              const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: Key('approve_btn_${item.id}'),
                      onPressed: () => _handleApprove(context, item),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        strings.tr('موافقة', 'Approve'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      key: Key('reject_btn_${item.id}'),
                      onPressed: () => _handleReject(context, item),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: semantic.danger,
                        side: BorderSide(color: semantic.danger.withValues(alpha: 0.6)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        strings.tr('رفض', 'Reject'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  AppTone _getCategoryTone(DecisionCategory category) {
    switch (category) {
      case DecisionCategory.discountOverride:
        return AppTone.info;
      case DecisionCategory.creditLimitOverride:
        return AppTone.warning;
      case DecisionCategory.largeExpense:
        return AppTone.danger;
      case DecisionCategory.unusualReturn:
        return AppTone.danger;
      case DecisionCategory.shiftVariance:
        return AppTone.warning;
    }
  }

  String _getCategoryLabel(AppStrings strings, DecisionCategory category) {
    switch (category) {
      case DecisionCategory.discountOverride:
        return strings.tr('خصم استثنائي', 'Discount Override');
      case DecisionCategory.creditLimitOverride:
        return strings.tr('تجاوز حد الآجل', 'Credit Limit Override');
      case DecisionCategory.largeExpense:
        return strings.tr('مصروفات استثنائية', 'Large Expense');
      case DecisionCategory.unusualReturn:
        return strings.tr('مرتجع استثنائي', 'Unusual Return');
      case DecisionCategory.shiftVariance:
        return strings.tr('عجز/زيادة وردية', 'Shift Variance');
    }
  }
}
