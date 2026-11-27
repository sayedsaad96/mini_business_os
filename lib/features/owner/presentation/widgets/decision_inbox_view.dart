import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                border: OutlineInputBorder(),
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
          ElevatedButton(
            onPressed: () {
              if (reasonController.text.trim().isNotEmpty) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.roseDanger,
              foregroundColor: Colors.white,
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
    return BlocConsumer<DecisionInboxCubit, DecisionInboxState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: AppTheme.roseDanger,
            ),
          );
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
              color: Colors.white,
              child: TabBar(
                controller: _tabController,
                indicatorColor: AppTheme.slatePrimary,
                labelColor: AppTheme.slatePrimary,
                unselectedLabelColor: Colors.grey.shade600,
                labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
                              color: AppTheme.amberWarning,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${state.pendingDecisions.length}',
                              style: const TextStyle(
                                color: Colors.white,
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
                  color: AppTheme.emeraldAction.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 56,
                  color: AppTheme.emeraldAction,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'لا توجد قرارات معلقة',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.slatePrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'كل طلبات الفروع تم البت فيها بنجاح',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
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
    final items = state.resolvedDecisions;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history_rounded, size: 56, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              const Text(
                'لا توجد قرارات سابقة',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.slatePrimary,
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
    final categoryColor = _getCategoryColor(item.category);
    final categoryLabel = _getCategoryLabel(item.category);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade200, width: 1),
      ),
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
                    color: categoryColor.withValues(alpha: 0.1),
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
                      color: AppTheme.amberWarning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.amberWarning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_rounded, size: 14, color: AppTheme.amberWarning),
                        SizedBox(width: 4),
                        Text(
                          'يتطلب رمز المالك',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.amberWarning,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!isPending)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: item.status == DecisionStatus.approved
                          ? AppTheme.emeraldAction.withValues(alpha: 0.1)
                          : AppTheme.roseDanger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      item.status == DecisionStatus.approved ? 'تمت الموافقة' : 'تم الرفض',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: item.status == DecisionStatus.approved
                            ? AppTheme.emeraldAction
                            : AppTheme.roseDanger,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Title & Description
            Text(
              item.title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.slatePrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.description,
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 12),

            // Requester and Branch details
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.person_outline_rounded, size: 16, color: Colors.grey.shade500),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.requesterName,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(Icons.storefront_outlined, size: 16, color: Colors.grey.shade500),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.branchName,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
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
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.slatePrimary,
                    ),
                  ),
                ],
              ],
            ),

            // Resolution reason for rejected items
            if (!isPending && item.resolutionNote != null && item.resolutionNote!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'ملاحظة: ${item.resolutionNote!}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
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
                      child: ElevatedButton(
                        key: Key('approve_btn_${item.id}'),
                        onPressed: () => _handleApprove(context, item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldAction,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                          foregroundColor: AppTheme.roseDanger,
                          side: const BorderSide(color: AppTheme.roseDanger),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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

  Color _getCategoryColor(DecisionCategory category) {
    switch (category) {
      case DecisionCategory.discountOverride:
        return const Color(0xFF0284C7); // Sky blue
      case DecisionCategory.creditLimitOverride:
        return AppTheme.amberWarning;
      case DecisionCategory.largeExpense:
        return const Color(0xFF7C3AED); // Purple
      case DecisionCategory.unusualReturn:
        return AppTheme.roseDanger;
      case DecisionCategory.shiftVariance:
        return const Color(0xFFD97706);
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
