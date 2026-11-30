import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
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
          child: _buildBadgeContent(context, state),
        );
      },
    );
  }

  Widget _buildBadgeContent(BuildContext context, SyncState state) {
    final AppTone tone;
    IconData icon;
    String label;
    bool showSpinner = false;

    if (state.hasError) {
      tone = AppTone.danger;
      icon = AppIcons.warning;
      label = state.pendingCount > 0
          ? '${state.pendingCount} معلق'
          : 'خطأ مزامنة';
    } else if (state.isSyncing) {
      tone = AppTone.warning;
      icon = AppIcons.sync;
      label = 'مزامنة...';
      showSpinner = true;
    } else if (!state.isOnline) {
      tone = AppTone.neutral;
      icon = AppIcons.cloudOff;
      label = state.pendingCount > 0
          ? '${state.pendingCount} معلق'
          : 'غير متصل';
    } else if (state.hasPendingEvents) {
      tone = AppTone.info;
      icon = AppIcons.sync;
      label = '${state.pendingCount} معلق';
    } else if (state.lastSyncedAt == null &&
        state.status != SyncStatus.success) {
      tone = AppTone.neutral;
      icon = AppIcons.sync;
      label = 'لم تتم المزامنة';
    } else {
      // Healthy synced
      tone = AppTone.success;
      icon = AppIcons.success;
      label = 'متزامن';
    }

    final (fg, bg) = tone.resolveColors(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withValues(alpha: 0.3)),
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
