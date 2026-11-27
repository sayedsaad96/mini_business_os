import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../../app/app_theme.dart';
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل تدقيق الموافقات والاستثناءات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          centerTitle: false,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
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
              child: BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
                builder: (context, state) {
                  if (state.isLoading && state.logs.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (state.logs.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.verified_outlined, size: 64, color: AppTheme.slateSecondary),
                          SizedBox(height: 16),
                          Text('لا توجد عمليات استثناء أو موافقات مسجلة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          SizedBox(height: 6),
                          Text('جميع العمليات المنفذة حتى الآن كانت ضمن الصلاحيات المباشرة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: state.logs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final log = state.logs[index];
                      return _buildAuditLogCard(context, log);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips(BuildContext context) {
    return BlocBuilder<ApprovalAuditCubit, ApprovalAuditState>(
      builder: (context, state) {
        final currentFilter = state.selectedFilter;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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

  Widget _buildAuditLogCard(BuildContext context, ApprovalLogEntry log) {
    final dateFormat = DateFormat('yyyy/MM/dd hh:mm a');
    final isEmergency = log.isEmergency;

    Color badgeBg;
    Color badgeColor;
    String badgeText;

    if (isEmergency) {
      badgeBg = const Color(0xFFFEF3C7);
      badgeColor = const Color(0xFFB45309);
      badgeText = 'تجاوز طوارئ';
    } else if (log.isApproved) {
      badgeBg = const Color(0xFFECFDF5);
      badgeColor = AppTheme.emeraldAction;
      badgeText = 'معتمد محلياً';
    } else {
      badgeBg = const Color(0xFFFFE4E6);
      badgeColor = AppTheme.roseDanger;
      badgeText = 'مرفوض';
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    log.actionType.arabicName,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slatePrimary),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: badgeColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              log.targetEntityDescription,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  'القيمة المطلوبة: ${log.requestedValue}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.roseDanger),
                ),
                const SizedBox(width: 8),
                Text(
                  '• (${log.policyLimit})',
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (log.approvedByUserName != null || log.approvedByUserId != null)
                        Text(
                          'اعتمد بواسطة: ${log.approvedByUserName ?? log.approvedByUserId}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.emeraldAction),
                        ),
                      if (log.reason != null && log.reason!.isNotEmpty)
                        Text(
                          'البيان / السبب: ${log.reason}',
                          style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppTheme.slateSecondary),
                        ),
                    ],
                  ),
                ),
                Text(
                  dateFormat.format(log.createdAt),
                  style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
