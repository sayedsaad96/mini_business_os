import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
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
    final cubit = context.read<SyncCubit>();
    final events = outboxEventsStream ??
        getIt<SyncRepository>().watchOutboxEvents(merchantId, branchId: branchId, limit: 10);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.85,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: BlocBuilder<SyncCubit, SyncState>(
          builder: (context, state) {
            return SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: state.isOnline ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        state.isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                        color: state.isOnline ? AppTheme.emeraldAction : AppTheme.slateSecondary,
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
                              color: AppTheme.slatePrimary,
                            ),
                          ),
                          Text(
                            state.isOnline
                                ? 'متصل بالإنترنت • تحقق من حالة المزامنة أدناه'
                                : 'غير متصل بالإنترنت • العمليات تسجل محلياً بأمان',
                            style: TextStyle(
                              fontSize: 12,
                              color: state.isOnline ? const Color(0xFF059669) : AppTheme.slateSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppTheme.slateSecondary),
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
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'أحداث بانتظار الإرسال',
                              style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${state.pendingCount}',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: state.pendingCount > 0 ? AppTheme.amberWarning : AppTheme.slatePrimary,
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
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'آخر مزامنة ناجحة',
                              style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              state.lastSyncedAt != null
                                  ? _formatTime(state.lastSyncedAt!)
                                  : 'لم تتم بعد',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.slatePrimary,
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
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: AppTheme.roseDanger, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.lastError!,
                            style: const TextStyle(fontSize: 12, color: AppTheme.roseDanger),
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
                ElevatedButton.icon(
                  onPressed: state.isSyncing ? null : () => cubit.sync(force: true),
                  icon: state.isSyncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(
                    state.isSyncing ? 'جارٍ المزامنة السحابية...' : 'مزامنة الآن',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.slatePrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 20),

                // Recent Outbox Activity Title
                const Text(
                  'سجل العمليات المعلقة والمزامنة حديثاً',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.slatePrimary,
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
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24.0),
                            child: Text(
                              'لا توجد عمليات مسجلة في قائمة الانتظار',
                              style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
                            ),
                          ),
                        );
                      }

                      return ListView.separated(
                        itemCount: events.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final event = events[index];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: _buildEventStatusIcon(event.status),
                            title: Text(
                              '${_translateEntityType(event.entityType)} (${_translateOperation(event.operation)})',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            subtitle: Text(
                              'المعرف: ${event.entityId.length > 8 ? event.entityId.substring(0, 8) : event.entityId} • ${_formatTime(event.createdAt)}',
                              style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                            ),
                            trailing: _buildStatusBadge(event.status),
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
      ),
    );
  }

  Widget _buildEventStatusIcon(SyncEventStatus status) {
    switch (status) {
      case SyncEventStatus.synced:
        return const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 18);
      case SyncEventStatus.syncing:
        return const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.amberWarning),
        );
      case SyncEventStatus.failed:
        return const Icon(Icons.cancel_rounded, color: AppTheme.roseDanger, size: 18);
      case SyncEventStatus.pending:
        return const Icon(Icons.access_time_rounded, color: AppTheme.slateSecondary, size: 18);
    }
  }

  Widget _buildStatusBadge(SyncEventStatus status) {
    Color bg;
    Color fg;
    String label;

    switch (status) {
      case SyncEventStatus.synced:
        bg = const Color(0xFFECFDF5);
        fg = const Color(0xFF059669);
        label = 'مكتمل';
        break;
      case SyncEventStatus.syncing:
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        label = 'جارٍ';
        break;
      case SyncEventStatus.failed:
        bg = const Color(0xFFFEF2F2);
        fg = AppTheme.roseDanger;
        label = 'فشل';
        break;
      case SyncEventStatus.pending:
        bg = const Color(0xFFF1F5F9);
        fg = AppTheme.slateSecondary;
        label = 'معلق';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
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
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
