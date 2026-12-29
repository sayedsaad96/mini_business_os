import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/repositories/sync_repository.dart';
import '../../data/services/connectivity_service.dart';
import 'sync_state.dart';

class SyncCubit extends Cubit<SyncState> {
  final SyncRepository _syncRepo;
  final ConnectivityService _connectivity;
  final String _merchantId;
  final String? _branchId;

  StreamSubscription<bool>? _connectivitySub;
  StreamSubscription<int>? _pendingCountSub;
  bool _receivedConnectivityUpdate = false;
  bool _closing = false;

  SyncCubit({
    required SyncRepository syncRepository,
    required ConnectivityService connectivityService,
    required this._merchantId,
    this._branchId,
  }) : _syncRepo = syncRepository,
       _connectivity = connectivityService,
       super(const SyncState()) {
    _initialize();
  }

  void _initialize() {
    // 1. Listen to connectivity changes
    _connectivitySub = _connectivity.onConnectivityChanged.listen((online) {
      if (_closing || isClosed) return;
      _receivedConnectivityUpdate = true;
      final wasOffline = !state.isOnline;
      emit(state.copyWith(isOnline: online));
      if (wasOffline && online) {
        // Auto-sync when reconnecting
        sync();
      }
    });

    // 2. Initial connectivity check
    _connectivity.checkOnline().then((online) {
      if (!_closing && !isClosed && !_receivedConnectivityUpdate) {
        emit(state.copyWith(isOnline: online));
      }
    });

    // 3. Watch pending outbox count
    _pendingCountSub = _syncRepo
        .watchPendingEventsCount(_merchantId, branchId: _branchId)
        .listen((count) {
          if (!_closing && !isClosed) {
            emit(state.copyWith(pendingCount: count));
          }
        });
  }

  Future<void> sync({bool force = false}) => _runSync(force: force);

  Future<void> _runSync({required bool force, bool resetFailed = false}) async {
    if (_closing || isClosed || state.isSyncing) return;

    emit(state.copyWith(status: SyncStatus.syncing, clearLastError: true));

    try {
      if (resetFailed) {
        await _syncRepo.retryFailedEvents(_merchantId, branchId: _branchId);
        if (_closing || isClosed) return;
      }
      final result = await _syncRepo.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
        force: force,
      );

      if (!_closing && !isClosed) {
        if (!result.isSuccess) {
          emit(
            state.copyWith(
              status: SyncStatus.error,
              lastError:
                  result.errorMessage ??
                  l10n(
                    'تعذر إكمال المزامنة. حاول مرة أخرى.',
                    'Unable to complete sync. Please try again.',
                  ),
              lastSessionResult: result,
            ),
          );
        } else {
          final remainingPending = await _syncRepo.getPendingEventsCount(
            _merchantId,
            branchId: _branchId,
          );
          if (_closing || isClosed) return;
          emit(
            state.copyWith(
              status: SyncStatus.success,
              pendingCount: remainingPending,
              lastSyncedAt: result.timestamp,
              lastSessionResult: result,
              clearLastError: true,
            ),
          );
        }
      }
    } catch (_) {
      if (!_closing && !isClosed) {
        emit(
          state.copyWith(
            status: SyncStatus.error,
            lastError: l10n(
              'تعذر إكمال المزامنة. حاول مرة أخرى.',
              'Unable to complete sync. Please try again.',
            ),
          ),
        );
      }
    }
  }

  Future<void> retryFailed() => _runSync(force: true, resetFailed: true);

  @override
  Future<void> close() async {
    _closing = true;
    final connectivity = _connectivitySub;
    final pendingCount = _pendingCountSub;
    await Future.wait<void>([
      super.close(),
      if (connectivity != null) connectivity.cancel(),
      if (pendingCount != null) pendingCount.cancel(),
    ]);
  }
}
