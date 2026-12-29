import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/owner_pulse_metrics.dart';
import '../../domain/repositories/owner_remote_repository.dart';
import 'owner_pulse_state.dart';

class OwnerPulseCubit extends Cubit<OwnerPulseState> {
  final OwnerRemoteRepository repository;
  final String merchantId;
  StreamSubscription<OwnerPulseMetrics>? _metricsSub;
  int _branchGeneration = 0;
  bool _closing = false;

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
    final generation = _branchGeneration;
    unawaited(_metricsSub?.cancel());
    _metricsSub = _repository
        .watchPulseMetrics(_merchantId, branchId: state.selectedBranchId)
        .listen(
          (metrics) {
            if (_isCurrent(generation)) {
              emit(
                state.copyWith(
                  status: OwnerPulseStatus.loaded,
                  metrics: metrics,
                  isRefreshing: false,
                  clearError: true,
                ),
              );
            }
          },
          onError: (Object _) {
            if (_isCurrent(generation)) {
              emit(
                state.copyWith(
                  status: OwnerPulseStatus.error,
                  clearMetrics: true,
                  errorMessage: l10n(
                    'تعذّر قراءة مؤشرات النشاط.',
                    'Unable to load business metrics.',
                  ),
                  isRefreshing: false,
                ),
              );
            }
          },
        );
  }

  Future<void> loadMetrics({bool isRefresh = false}) async {
    if (_closing || isClosed) return;
    final generation = _branchGeneration;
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
      if (_isCurrent(generation)) {
        emit(
          state.copyWith(
            status: OwnerPulseStatus.loaded,
            metrics: metrics,
            isRefreshing: false,
            clearError: true,
          ),
        );
      }
    } catch (_) {
      if (_isCurrent(generation)) {
        emit(
          state.copyWith(
            status: OwnerPulseStatus.error,
            clearMetrics: true,
            errorMessage: l10n(
              'تعذّر قراءة مؤشرات النشاط.',
              'Unable to load business metrics.',
            ),
            isRefreshing: false,
          ),
        );
      }
    }
  }

  Future<void> selectBranch(String? branchId) async {
    if (_closing || isClosed) return;
    if (state.selectedBranchId == branchId) return loadMetrics();
    _branchGeneration++;
    emit(
      state.copyWith(
        selectedBranchId: branchId,
        clearSelectedBranch: branchId == null,
        clearMetrics: true,
      ),
    );
    _initStream();
    await loadMetrics();
  }

  Future<void> refresh() async {
    await loadMetrics(isRefresh: true);
  }

  bool _isCurrent(int generation) =>
      !_closing && !isClosed && _branchGeneration == generation;

  @override
  Future<void> close() async {
    _closing = true;
    final metrics = _metricsSub;
    await Future.wait<void>([
      super.close(),
      if (metrics != null) metrics.cancel(),
    ]);
  }
}
