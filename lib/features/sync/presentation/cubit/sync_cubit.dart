import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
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

  SyncCubit({
    required SyncRepository syncRepository,
    required ConnectivityService connectivityService,
    required this._merchantId,
    this._branchId,
  })  : _syncRepo = syncRepository,
        _connectivity = connectivityService,
        super(const SyncState()) {
    _initialize();
  }

  void _initialize() {
    // 1. Listen to connectivity changes
    _connectivitySub = _connectivity.onConnectivityChanged.listen((online) {
      final wasOffline = !state.isOnline;
      emit(state.copyWith(isOnline: online));
      if (wasOffline && online) {
        // Auto-sync when reconnecting
        sync();
      }
    });

    // 2. Initial connectivity check
    _connectivity.checkOnline().then((online) {
      if (!isClosed) {
        emit(state.copyWith(isOnline: online));
      }
    });

    // 3. Watch pending outbox count
    _pendingCountSub = _syncRepo.watchPendingEventsCount(_merchantId).listen((count) {
      if (!isClosed) {
        emit(state.copyWith(pendingCount: count));
      }
    });
  }

  Future<void> sync({bool force = false}) async {
    if (state.isSyncing) return;

    emit(state.copyWith(
      status: SyncStatus.syncing,
      clearLastError: true,
    ));

    try {
      final result = await _syncRepo.syncAll(
        merchantId: _merchantId,
        branchId: _branchId,
        force: force,
      );

      if (!isClosed) {
        if (result.errorMessage != null && !result.isConnected) {
          emit(state.copyWith(
            status: SyncStatus.error,
            isOnline: false,
            lastError: result.errorMessage,
            lastSessionResult: result,
          ));
        } else if (result.errorMessage != null) {
          emit(state.copyWith(
            status: SyncStatus.error,
            lastError: result.errorMessage,
            lastSessionResult: result,
          ));
        } else {
          final remainingPending = await _syncRepo.getPendingEventsCount(_merchantId);
          emit(state.copyWith(
            status: SyncStatus.success,
            pendingCount: remainingPending,
            lastSyncedAt: result.timestamp,
            lastSessionResult: result,
            clearLastError: true,
          ));
        }
      }
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          status: SyncStatus.error,
          lastError: e.toString(),
        ));
      }
    }
  }

  Future<void> retryFailed() async {
    await _syncRepo.retryFailedEvents(_merchantId);
    await sync(force: true);
  }

  @override
  Future<void> close() async {
    await _connectivitySub?.cancel();
    await _pendingCountSub?.cancel();
    return super.close();
  }
}
