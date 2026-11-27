import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_theme.dart';
import '../../domain/models/sync_event.dart';
import '../cubit/sync_cubit.dart';
import '../cubit/sync_state.dart';
import 'sync_status_sheet.dart';

class SyncStatusBadge extends StatelessWidget {
  final String merchantId;
  final String? branchId;
  final SyncCubit? cubit;
  final Stream<List<SyncEvent>>? outboxEventsStream;

  const SyncStatusBadge({
    super.key,
    required this.merchantId,
    this.branchId,
    this.cubit,
    this.outboxEventsStream,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveCubit = cubit ?? context.read<SyncCubit?>();
    if (effectiveCubit == null) return const SizedBox.shrink();
    return BlocBuilder<SyncCubit, SyncState>(
      bloc: effectiveCubit,
      builder: (context, state) {
        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openSyncSheet(context, effectiveCubit),
          child: _buildBadgeContent(state),
        );
      },
    );
  }

  Widget _buildBadgeContent(SyncState state) {
    Color bg;
    Color border;
    Color fg;
    IconData icon;
    String label;
    bool showSpinner = false;

    if (state.hasError) {
      bg = const Color(0xFFFEF2F2);
      border = const Color(0xFFFECACA);
      fg = AppTheme.roseDanger;
      icon = Icons.sync_problem_rounded;
      label = state.pendingCount > 0
          ? '${state.pendingCount} معلق'
          : 'خطأ مزامنة';
    } else if (state.isSyncing) {
      bg = const Color(0xFFFEF3C7);
      border = const Color(0xFFFDE68A);
      fg = const Color(0xFFD97706);
      icon = Icons.sync_rounded;
      label = 'مزامنة...';
      showSpinner = true;
    } else if (!state.isOnline) {
      bg = const Color(0xFFF1F5F9);
      border = const Color(0xFFCBD5E1);
      fg = AppTheme.slateSecondary;
      icon = Icons.cloud_off_rounded;
      label = state.pendingCount > 0
          ? '${state.pendingCount} معلق'
          : 'غير متصل';
    } else if (state.hasPendingEvents) {
      bg = const Color(0xFFEFF6FF);
      border = const Color(0xFFBFDBFE);
      fg = const Color(0xFF2563EB);
      icon = Icons.cloud_queue_rounded;
      label = '${state.pendingCount} معلق';
    } else if (state.lastSyncedAt == null &&
        state.status != SyncStatus.success) {
      bg = const Color(0xFFF1F5F9);
      border = const Color(0xFFCBD5E1);
      fg = AppTheme.slateSecondary;
      icon = Icons.cloud_queue_rounded;
      label = 'لم تتم المزامنة';
    } else {
      // Healthy synced
      bg = const Color(0xFFECFDF5);
      border = const Color(0xFFA7F3D0);
      fg = const Color(0xFF059669);
      icon = Icons.cloud_done_rounded;
      label = 'متزامن';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSpinner)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else
            Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openSyncSheet(BuildContext context, SyncCubit cubit) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: _CloseSheetWithCubit(
          cubit: cubit,
          child: SyncStatusSheet(
            merchantId: merchantId,
            branchId: branchId,
            outboxEventsStream: outboxEventsStream,
          ),
        ),
      ),
    );
  }
}

class _CloseSheetWithCubit extends StatefulWidget {
  const _CloseSheetWithCubit({required this.cubit, required this.child});
  final SyncCubit cubit;
  final Widget child;

  @override
  State<_CloseSheetWithCubit> createState() => _CloseSheetWithCubitState();
}

class _CloseSheetWithCubitState extends State<_CloseSheetWithCubit> {
  StreamSubscription<SyncState>? _subscription;
  ModalRoute<dynamic>? _route;
  NavigatorState? _navigator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _navigator = Navigator.of(context);
    _subscription ??= widget.cubit.stream.listen(
      (_) {},
      onDone: () {
        final route = _route;
        if (mounted && route != null && route.isActive) {
          _navigator?.removeRoute(route);
        }
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
