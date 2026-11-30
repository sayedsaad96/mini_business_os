import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/models/approval_log_entry.dart';
import '../cubit/approval_audit_cubit.dart';
import '../cubit/approval_audit_state.dart';

class ApprovalAuditScreen extends StatelessWidget {
  final String merchantId;
  final String? branchId;

  const ApprovalAuditScreen({
    super.key,
    required this.merchantId,
    this.branchId,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل تدقيق الموافقات والاستثناءات'),
        centerTitle: false,
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            onPressed: () {
              final cubit = context.read<ApprovalAuditCubit>();
              cubit.loadLogs(
                merchantId: merchantId,
                branchId: branchId,
                filter: cubit.state.selectedFilter,
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterChips(context),
          const Divider(height: 1),
          Expanded(
            child: AppSwitcher(
              child: BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
                builder: (context, state) {
                  if (state.isLoading && state.logs.isEmpty) {
                    return const LoadingView(key: ValueKey('audit-loading'), items: 6);
                  }

                  if (state.logs.isEmpty) {
                    return const EmptyStateView(
                      key: ValueKey('audit-empty'),
                      icon: AppIcons.roles,
                      title: 'لا توجد عمليات استثناء أو موافقات مسجلة',
                      hint: 'جميع العمليات المنفذة حتى الآن كانت ضمن الصلاحيات المباشرة',
                    );
                  }

                  return ListView.separated(
                    key: const ValueKey('audit-list'),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: state.logs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final log = state.logs[index];
                      return _buildAuditLogCard(context, log, index);
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips(BuildContext context) {
    return BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
      builder: (context, state) {
        final currentFilter = state.selectedFilter;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
          child: Row(
            children: [
              FilterChip(
                label: const Text('الكل'),
                selected: currentFilter == null,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('خصومات'),
                selected: currentFilter == ApprovalActionType.discount,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId, filter: ApprovalActionType.discount),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('استرداد مرتجع'),
                selected: currentFilter == ApprovalActionType.refund,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId, filter: ApprovalActionType.refund),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('إلغاء فواتير'),
                selected: currentFilter == ApprovalActionType.cancellation,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId, filter: ApprovalActionType.cancellation),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('مصروفات'),
                selected: currentFilter == ApprovalActionType.expense,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId, filter: ApprovalActionType.expense),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('عجز وردية'),
                selected: currentFilter == ApprovalActionType.shiftVariance,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(merchantId: merchantId, branchId: branchId, filter: ApprovalActionType.shiftVariance),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAuditLogCard(BuildContext context, ApprovalLogEntry log, int index) {
    final dateFormat = DateFormat('yyyy/MM/dd hh:mm a');
    final semantic = AppSemanticColors.of(context);
    final isEmergency = log.isEmergency;

    final AppTone badgeTone;
    final String badgeText;

    if (isEmergency) {
      badgeTone = AppTone.warning;
      badgeText = 'تجاوز طوارئ';
    } else if (log.isApproved) {
      badgeTone = AppTone.success;
      badgeText = 'معتمد محلياً';
    } else {
      badgeTone = AppTone.danger;
      badgeText = 'مرفوض';
    }

    return StaggeredEntrance(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                StatusPill(
                  label: log.actionType.arabicName,
                  tone: AppTone.info,
                ),
                StatusPill(
                  label: badgeText,
                  tone: badgeTone,
                  icon: isEmergency ? AppIcons.warning : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              log.targetEntityDescription,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: semantic.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: Text(
                    'القيمة المطلوبة: ${log.requestedValue}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: semantic.danger,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '• (${log.policyLimit})',
                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                ),
              ],
            ),
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'طلب بواسطة: ${log.requestedByUserName ?? log.requestedByUserId}',
                        style: TextStyle(fontSize: 12, color: semantic.textPrimary),
                      ),
                      if (log.approvedByUserName != null || log.approvedByUserId != null)
                        Text(
                          'اعتمد بواسطة: ${log.approvedByUserName ?? log.approvedByUserId}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: semantic.success,
                          ),
                        ),
                      if (log.reason != null && log.reason!.isNotEmpty)
                        Text(
                          'البيان / السبب: ${log.reason}',
                          style: TextStyle(
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                            color: semantic.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  dateFormat.format(log.createdAt),
                  style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
