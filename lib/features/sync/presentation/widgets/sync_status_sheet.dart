import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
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
    final strings = context.l10n;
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
                        Text(
                          strings.tr(
                            'المزامنة السحابية وقائمة الانتظار',
                            'Cloud Sync & Outbox Queue',
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          state.isOnline
                              ? strings.tr(
                                  'متصل بالإنترنت • تحقق من حالة المزامنة أدناه',
                                  'Online • Check sync status below',
                                )
                              : strings.tr(
                                  'غير متصل بالإنترنت • العمليات تسجل محلياً بأمان',
                                  'Offline • Operations are saved locally',
                                ),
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
                            strings.tr(
                              'أحداث بانتظار الإرسال',
                              'Pending events',
                            ),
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
                            strings.tr(
                              'آخر مزامنة ناجحة',
                              'Last successful sync',
                            ),
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            state.lastSyncedAt != null
                                ? strings.formatTime(state.lastSyncedAt!.toLocal())
                                : strings.tr('لم تتم بعد', 'Not synced yet'),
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
                        child: Text(
                          strings.retry,
                          style: const TextStyle(fontSize: 12),
                        ),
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
                  state.isSyncing
                      ? strings.tr('جارٍ المزامنة السحابية...', 'Syncing...')
                      : strings.tr('مزامنة الآن', 'Sync Now'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 20),

              // Recent Outbox Activity Title
              Text(
                strings.tr(
                  'سجل العمليات المعلقة والمزامنة حديثاً',
                  'Recent Pending & Synced Events',
                ),
                style: const TextStyle(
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
                            strings.tr(
                              'لا توجد عمليات مسجلة في قائمة الانتظار',
                              'No events recorded in the outbox queue',
                            ),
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
                            '${_translateEntityType(strings, event.entityType)} (${_translateOperation(strings, event.operation)})',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${strings.tr('المعرف', 'ID')}: ${event.entityId.length > 8 ? event.entityId.substring(0, 8) : event.entityId} • ${strings.formatTime(event.createdAt.toLocal())}'
                            '${flagged ? '\n${strings.tr('أثر فترة الإلغاء', 'Revocation window impact')}: ${event.windowUncertain ? strings.tr('غير مؤكد', 'Uncertain') : strings.tr('مؤكد', 'Confirmed')}${window == null ? '' : ' • ${strings.tr('وقت الإلغاء', 'Revoked at')}: ${strings.formatDateTime24(window.toLocal(), dateSeparator: '-')}'}${event.windowNote == null ? '' : '\n${event.windowNote}'}' : ''}',
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                          trailing: flagged
                              ? StatusPill(
                                  label: strings.tr(
                                    'يحتاج مراجعة المالك',
                                    'Needs Owner Review',
                                  ),
                                  tone: AppTone.warning,
                                )
                              : _buildStatusBadge(strings, event.status),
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

  Widget _buildStatusBadge(AppStrings strings, SyncEventStatus status) {
    switch (status) {
      case SyncEventStatus.synced:
        return StatusPill(
          label: strings.tr('مكتمل', 'Synced'),
          tone: AppTone.success,
        );
      case SyncEventStatus.syncing:
        return StatusPill(
          label: strings.tr('جارٍ', 'Syncing'),
          tone: AppTone.warning,
        );
      case SyncEventStatus.failed:
        return StatusPill(
          label: strings.tr('فشل', 'Failed'),
          tone: AppTone.danger,
        );
      case SyncEventStatus.pending:
        return StatusPill(
          label: strings.tr('معلق', 'Pending'),
          tone: AppTone.neutral,
        );
    }
  }

  String _translateEntityType(AppStrings strings, String type) {
    switch (type) {
      case 'sale':
        return strings.tr('فاتورة بيع', 'Sale Invoice');
      case 'customer':
        return strings.tr('عميل', 'Customer');
      case 'supplier':
        return strings.tr('مورد', 'Supplier');
      case 'expense':
        return strings.tr('مصروف', 'Expense');
      case 'stock_movement':
        return strings.tr('حركة مخزن', 'Stock Movement');
      default:
        return type;
    }
  }

  String _translateOperation(AppStrings strings, String op) {
    switch (op) {
      case 'insert':
        return strings.tr('إضافة', 'Insert');
      case 'update':
        return strings.tr('تعديل', 'Update');
      case 'delete':
        return strings.tr('حذف', 'Delete');
      default:
        return op;
    }
  }
}
