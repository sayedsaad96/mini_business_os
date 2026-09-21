import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../domain/repositories/owner_remote_repository.dart';
import 'owner_pulse_state.dart';

class OwnerPulseCubit extends Cubit<OwnerPulseState> {
  final OwnerRemoteRepository repository;
  final String merchantId;
  StreamSubscription? _metricsSub;

  OwnerRemoteRepository get _repository => repository;
  String get _merchantId => merchantId;

  OwnerPulseCubit({
    required this.repository,
    required this.merchantId,
    String? initialBranchId,
  }) : super(OwnerPulseState(selectedBranchId: initialBranchId)) {
    _initStream();
  }

  void _initStream() {
    _metricsSub?.cancel();
    _metricsSub = _repository
        .watchPulseMetrics(_merchantId, branchId: state.selectedBranchId)
        .listen(
      (metrics) {
        if (!isClosed) {
          emit(state.copyWith(
            status: OwnerPulseStatus.loaded,
            metrics: metrics,
            isRefreshing: false,
            clearError: true,
          ));
        }
      },
      onError: (e) {
        if (!isClosed) {
          emit(state.copyWith(
            status: OwnerPulseStatus.error,
            errorMessage: e.toString(),
            isRefreshing: false,
          ));
        }
      },
    );
  }

  Future<void> loadMetrics({bool isRefresh = false}) async {
    if (isRefresh) {
      emit(state.copyWith(isRefreshing: true, clearError: true));
    } else {
      emit(state.copyWith(status: OwnerPulseStatus.loading, clearError: true));
    }

    try {
      final metrics = await _repository.getPulseMetrics(
        _merchantId,
        branchId: state.selectedBranchId,
      );
      if (!isClosed) {
        emit(state.copyWith(
          status: OwnerPulseStatus.loaded,
          metrics: metrics,
          isRefreshing: false,
          clearError: true,
        ));
      }
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          status: OwnerPulseStatus.error,
          errorMessage: e.toString(),
          isRefreshing: false,
        ));
      }
    }
  }

  Future<void> selectBranch(String? branchId) async {
    emit(state.copyWith(
      selectedBranchId: branchId,
      clearSelectedBranch: branchId == null,
    ));
    _initStream();
    await loadMetrics();
  }

  Future<void> refresh() async {
    await loadMetrics(isRefresh: true);
  }

  @override
  Future<void> close() async {
    await _metricsSub?.cancel();
    return super.close();
  }
}
