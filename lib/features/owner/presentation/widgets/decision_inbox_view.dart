import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_snack_bar.dart';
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
      final pin = await showOwnerPinConfirmDialog(
        context,
        title: 'تأكيد برمز المالك',
        prompt: 'يتطلب هذا الإجراء إدخال رمز المالك لتأكيد الموافقة',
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
      builder: (dialogContext) => AlertDialog(
        title: const Text(
          'سبب الرفض',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'يرجى توضيح سبب رفض الطلب للكاشير:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(
                hintText: 'اكتب سبب الرفض هنا...',
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (reasonController.text.trim().isNotEmpty) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppSemanticColors.of(context).danger,
              foregroundColor: AppSemanticColors.of(context).dangerContainer,
            ),
            child: const Text('تأكيد الرفض'),
          ),
        ],
      ),
    );

    if (confirmed == true && reasonController.text.trim().isNotEmpty) {
      await cubit.reject(item.id, reason: reasonController.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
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
              child: TabBar(
                controller: _tabController,
                tabs: [
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Flexible(
                          child: Text(
                            'بانتظار القرار',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (state.pendingDecisions.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                  const Tab(text: 'سجل القرارات'),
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
    final semantic = AppSemanticColors.of(context);
    final items = state.pendingDecisions;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: semantic.successContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  AppIcons.success,
                  size: 56,
                  color: semantic.success,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'لا توجد قرارات معلقة',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: semantic.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'كل طلبات الفروع تم البت فيها بنجاح',
                style: TextStyle(fontSize: 13, color: semantic.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        final isLoading = state.actionLoadingId == item.id;
        return _buildDecisionCard(context, item, isPending: true, isLoading: isLoading);
      },
    );
  }

  Widget _buildResolvedTab(BuildContext context, DecisionInboxState state) {
    final semantic = AppSemanticColors.of(context);
    final items = state.resolvedDecisions;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.history, size: 56, color: semantic.textFaint),
              const SizedBox(height: 16),
              Text(
                'لا توجد قرارات سابقة',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: semantic.textPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildDecisionCard(context, item, isPending: false);
      },
    );
  }

  Widget _buildDecisionCard(
    BuildContext context,
    DecisionItem item, {
    required bool isPending,
    bool isLoading = false,
  }) {
    final semantic = AppSemanticColors.of(context);
    final categoryTone = _getCategoryTone(item.category);
    final (categoryColor, categoryContainer) = categoryTone.resolveColors(context);
    final categoryLabel = _getCategoryLabel(item.category);

    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Category & Sensitive Badge
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: categoryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    categoryLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: categoryColor,
                    ),
                  ),
                ),
                if (item.isSensitive && isPending)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: semantic.warningContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: semantic.warning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.lock, size: 14, color: semantic.warning),
                        const SizedBox(width: 4),
                        Text(
                          'يتطلب رمز المالك',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: semantic.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!isPending) ...[
                  if (item.isEmergencyOverride) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: semantic.warningContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'تجاوز طارئ',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: semantic.warning,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Builder(
                    builder: (context) {
                      final (label, tone) = switch (item.status) {
                        DecisionStatus.approved => ('تمت الموافقة', AppTone.success),
                        DecisionStatus.consumed => ('مستهلكة', AppTone.info),
                        DecisionStatus.rejected => ('تم الرفض', AppTone.danger),
                        DecisionStatus.expired => ('منتهية الصلاحية', AppTone.warning),
                        DecisionStatus.cancelled => ('ملغاة', AppTone.neutral),
                        DecisionStatus.pending => ('بانتظار القرار', AppTone.warning),
                      };
                      final (fg, bg) = tone.resolveColors(context);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: fg,
                          ),
                        ),
                      );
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
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: semantic.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.description,
              style: TextStyle(
                fontSize: 13,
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
                      Icon(AppIcons.person, size: 16, color: semantic.textFaint),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.requesterName,
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(AppIcons.store, size: 16, color: semantic.textFaint),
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
                    Money(item.requestedValue).formatted,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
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
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: semantic.innerTile,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.resolvedBy != null && item.resolvedBy!.isNotEmpty)
                      Text(
                        'بواسطة: ${item.resolvedBy!}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: semantic.textSecondary,
                        ),
                      ),
                    if (item.resolutionNote != null &&
                        item.resolutionNote!.isNotEmpty)
                      Text(
                        'ملاحظة: ${item.resolutionNote!}',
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
                        child: const Text('موافقة', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        key: Key('reject_btn_${item.id}'),
                        onPressed: () => _handleReject(context, item),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: semantic.danger,
                          side: BorderSide(color: semantic.danger),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: const Text('رفض', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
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

  String _getCategoryLabel(DecisionCategory category) {
    switch (category) {
      case DecisionCategory.discountOverride:
        return 'خصم استثنائي';
      case DecisionCategory.creditLimitOverride:
        return 'تجاوز حد الآجل';
      case DecisionCategory.largeExpense:
        return 'مصروفات استثنائية';
      case DecisionCategory.unusualReturn:
        return 'مرتجع استثنائي';
      case DecisionCategory.shiftVariance:
        return 'عجز/زيادة وردية';
    }
  }
}
