import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/sync_event.dart';
import '../../domain/repositories/sync_repository.dart';
import '../cubit/sync_cubit.dart';
import '../cubit/sync_state.dart';

class SyncStatusSheet extends StatelessWidget {
  final String merchantId;
  final String? branchId;
  final Stream<List<SyncEvent>>? outboxEventsStream;

  const SyncStatusSheet({
    super.key,
    required this.merchantId,
    this.branchId,
    this.outboxEventsStream,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final cubit = context.read<SyncCubit>();
    final events = outboxEventsStream ??
        getIt<SyncRepository>().watchOutboxEvents(merchantId, branchId: branchId, limit: 10);

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: BlocBuilder<SyncCubit, SyncState>(
        builder: (context, state) {
          return SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: state.isOnline ? semantic.successContainer : semantic.innerTile,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      state.isOnline ? AppIcons.wifi : AppIcons.cloudOff,
                      color: state.isOnline ? semantic.success : semantic.textSecondary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'المزامنة السحابية وقائمة الانتظار',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          state.isOnline
                              ? 'متصل بالإنترنت • تحقق من حالة المزامنة أدناه'
                              : 'غير متصل بالإنترنت • العمليات تسجل محلياً بأمان',
                          style: TextStyle(
                            fontSize: 12,
                            color: state.isOnline ? semantic.success : semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Metrics cards
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: semantic.innerTile,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: semantic.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'أحداث بانتظار الإرسال',
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${state.pendingCount}',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: state.pendingCount > 0 ? semantic.warning : semantic.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: semantic.innerTile,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: semantic.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'آخر مزامنة ناجحة',
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            state.lastSyncedAt != null
                                ? _formatTime(state.lastSyncedAt!)
                                : 'لم تتم بعد',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: semantic.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Error Banner if present
              if (state.lastError != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.dangerContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: semantic.danger.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.error, color: semantic.danger, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.lastError!,
                          style: TextStyle(fontSize: 12, color: semantic.danger),
                        ),
                      ),
                      TextButton(
                        onPressed: () => cubit.retryFailed(),
                        child: const Text('إعادة المحاولة', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Action Button
              FilledButton.icon(
                onPressed: state.isSyncing ? null : () => cubit.sync(force: true),
                icon: state.isSyncing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: semantic.cardBackground),
                      )
                    : const Icon(AppIcons.sync),
                label: Text(
                  state.isSyncing ? 'جارٍ المزامنة السحابية...' : 'مزامنة الآن',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 20),

              // Recent Outbox Activity Title
              const Text(
                'سجل العمليات المعلقة والمزامنة حديثاً',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),

              // Outbox list stream
              SizedBox(
                height: 180,
                child: StreamBuilder<List<SyncEvent>>(
                  stream: events,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                    }

                    final events = snapshot.data ?? [];
                    if (events.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Text(
                            'لا توجد عمليات مسجلة في قائمة الانتظار',
                            style: TextStyle(color: semantic.textSecondary, fontSize: 13),
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: events.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final event = events[index];
                        final window = event.revocationWindow;
                        final flagged =
                            window != null ||
                            event.windowUncertain ||
                            event.windowNote != null;
                        return ListTile(
                          dense: true,
                          isThreeLine: flagged,
                          contentPadding: EdgeInsets.zero,
                          leading: _buildEventStatusIcon(context, event.status),
                          title: Text(
                            '${_translateEntityType(event.entityType)} (${_translateOperation(event.operation)})',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          subtitle: Text(
                            'المعرف: ${event.entityId.length > 8 ? event.entityId.substring(0, 8) : event.entityId} • ${_formatTime(event.createdAt)}'
                            '${flagged ? '\nأثر فترة الإلغاء: ${event.windowUncertain ? 'غير مؤكد' : 'مؤكد'}${window == null ? '' : ' • وقت الإلغاء: ${_formatDateTime(window)}'}${event.windowNote == null ? '' : '\n${event.windowNote}'}' : ''}',
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                          trailing: flagged
                              ? const StatusPill(
                                  label: 'Needs Owner Review',
                                  tone: AppTone.warning,
                                )
                              : _buildStatusBadge(event.status),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ));
        },
      ),
    );
  }

  Widget _buildEventStatusIcon(BuildContext context, SyncEventStatus status) {
    final semantic = AppSemanticColors.of(context);
    switch (status) {
      case SyncEventStatus.synced:
        return Icon(AppIcons.success, color: semantic.success, size: 18);
      case SyncEventStatus.syncing:
        return SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: semantic.warning),
        );
      case SyncEventStatus.failed:
        return Icon(AppIcons.error, color: semantic.danger, size: 18);
      case SyncEventStatus.pending:
        return Icon(AppIcons.pending, color: semantic.textSecondary, size: 18);
    }
  }

  Widget _buildStatusBadge(SyncEventStatus status) {
    switch (status) {
      case SyncEventStatus.synced:
        return const StatusPill(label: 'مكتمل', tone: AppTone.success);
      case SyncEventStatus.syncing:
        return const StatusPill(label: 'جارٍ', tone: AppTone.warning);
      case SyncEventStatus.failed:
        return const StatusPill(label: 'فشل', tone: AppTone.danger);
      case SyncEventStatus.pending:
        return const StatusPill(label: 'معلق', tone: AppTone.neutral);
    }
  }

  String _translateEntityType(String type) {
    switch (type) {
      case 'sale':
        return 'فاتورة بيع';
      case 'customer':
        return 'عميل';
      case 'supplier':
        return 'مورد';
      case 'expense':
        return 'مصروف';
      case 'stock_movement':
        return 'حركة مخزن';
      default:
        return type;
    }
  }

  String _translateOperation(String op) {
    switch (op) {
      case 'insert':
        return 'إضافة';
      case 'update':
        return 'تعديل';
      case 'delete':
        return 'حذف';
      default:
        return op;
    }
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final date =
        '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    return '$date ${_formatTime(local)}';
  }
}
