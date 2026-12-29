import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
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
    ApprovalAuditCubit? existing;
    try {
      existing = context.read<ApprovalAuditCubit>();
    } catch (_) {}

    final view = _ApprovalAuditView(merchantId: merchantId, branchId: branchId);
    if (existing != null) return view;

    return BlocProvider<ApprovalAuditCubit>(
      create: (_) =>
          getIt<ApprovalAuditCubit>()
            ..loadLogs(merchantId: merchantId, branchId: branchId),
      child: view,
    );
  }
}

class _ApprovalAuditView extends StatelessWidget {
  final String merchantId;
  final String? branchId;

  const _ApprovalAuditView({required this.merchantId, this.branchId});

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.audit,
          title: strings.tr(
            'سجل تدقيق الموافقات والاستثناءات',
            'Approvals & Exceptions Audit Log',
          ),
          tone: AppTone.warning,
        ),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: strings.tr('تحديث', 'Refresh'),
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
      body: PageContainer(
        maxWidth: 960,
        child: Column(
          children: [
            _buildFilterChips(context),
            const Divider(height: 1),
            Expanded(
              child: AppSwitcher(
                child: BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
                  builder: (context, state) {
                    if (state.isLoading && state.logs.isEmpty) {
                      return const LoadingView(
                        key: ValueKey('audit-loading'),
                        items: 6,
                      );
                    }

                    if (state.logs.isEmpty) {
                      return EmptyStateView(
                        key: const ValueKey('audit-empty'),
                        icon: AppIcons.roles,
                        title: strings.tr(
                          'لا توجد عمليات استثناء أو موافقات مسجلة',
                          'No exceptions or approvals recorded',
                        ),
                        hint: strings.tr(
                          'جميع العمليات المنفذة حتى الآن كانت ضمن الصلاحيات المباشرة',
                          'All operations so far stayed within direct permissions',
                        ),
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
      ),
    );
  }

  Widget _buildFilterChips(BuildContext context) {
    final strings = context.l10n;
    return BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
      builder: (context, state) {
        final currentFilter = state.selectedFilter;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: 10,
          ),
          child: Row(
            children: [
              FilterChip(
                label: Text(strings.tr('الكل', 'All')),
                selected: currentFilter == null,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(strings.tr('خصومات', 'Discounts')),
                selected: currentFilter == ApprovalActionType.discount,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                  filter: ApprovalActionType.discount,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(strings.tr('استرداد مرتجع', 'Refunds')),
                selected: currentFilter == ApprovalActionType.refund,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                  filter: ApprovalActionType.refund,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(strings.tr('إلغاء فواتير', 'Cancellations')),
                selected: currentFilter == ApprovalActionType.cancellation,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                  filter: ApprovalActionType.cancellation,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(strings.tr('مصروفات', 'Expenses')),
                selected: currentFilter == ApprovalActionType.expense,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                  filter: ApprovalActionType.expense,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(strings.tr('عجز وردية', 'Shift Variance')),
                selected: currentFilter == ApprovalActionType.shiftVariance,
                onSelected: (_) => context.read<ApprovalAuditCubit>().loadLogs(
                  merchantId: merchantId,
                  branchId: branchId,
                  filter: ApprovalActionType.shiftVariance,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAuditLogCard(
    BuildContext context,
    ApprovalLogEntry log,
    int index,
  ) {
    final strings = context.l10n;
    final semantic = AppSemanticColors.of(context);
    final isEmergency = log.isEmergency;

    final AppTone badgeTone;
    final String badgeText;

    if (isEmergency) {
      badgeTone = AppTone.warning;
      badgeText = strings.tr('تجاوز طوارئ', 'Emergency Override');
    } else if (log.isApproved) {
      badgeTone = AppTone.success;
      badgeText = strings.tr('معتمد محلياً', 'Approved Locally');
    } else {
      badgeTone = AppTone.danger;
      badgeText = strings.tr('مرفوض', 'Rejected');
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
                  label: log.actionType.localizedName(strings.isEnglish),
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
                    strings.tr(
                      'القيمة المطلوبة: ${log.requestedValue}',
                      'Requested value: ${log.requestedValue}',
                    ),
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
                        strings.tr(
                          'طلب بواسطة: ${log.requestedByUserName ?? log.requestedByUserId}',
                          'Requested by: ${log.requestedByUserName ?? log.requestedByUserId}',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: semantic.textPrimary,
                        ),
                      ),
                      if (log.approvedByUserName != null ||
                          log.approvedByUserId != null)
                        Text(
                          strings.tr(
                            'اعتمد بواسطة: ${log.approvedByUserName ?? log.approvedByUserId}',
                            'Approved by: ${log.approvedByUserName ?? log.approvedByUserId}',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: semantic.success,
                          ),
                        ),
                      if (log.reason != null && log.reason!.isNotEmpty)
                        Text(
                          strings.tr(
                            'البيان / السبب: ${log.reason}',
                            'Reason: ${log.reason}',
                          ),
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
                  strings.formatDateTime(log.createdAt),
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
