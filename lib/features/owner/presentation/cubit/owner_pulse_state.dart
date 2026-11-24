import 'package:equatable/equatable.dart';

import '../../domain/models/owner_pulse_metrics.dart';

enum OwnerPulseStatus { initial, loading, loaded, error }

class OwnerPulseState extends Equatable {
  final OwnerPulseStatus status;
  final OwnerPulseMetrics? metrics;
  final String? selectedBranchId;
  final bool isRefreshing;
  final String? errorMessage;

  const OwnerPulseState({
    this.status = OwnerPulseStatus.initial,
    this.metrics,
    this.selectedBranchId,
    this.isRefreshing = false,
    this.errorMessage,
  });

  OwnerPulseState copyWith({
    OwnerPulseStatus? status,
    OwnerPulseMetrics? metrics,
    String? selectedBranchId,
    bool? isRefreshing,
    String? errorMessage,
    bool clearSelectedBranch = false,
    bool clearMetrics = false,
    bool clearError = false,
  }) {
    return OwnerPulseState(
      status: status ?? this.status,
      metrics: clearMetrics ? null : (metrics ?? this.metrics),
      selectedBranchId: clearSelectedBranch
          ? null
          : (selectedBranchId ?? this.selectedBranchId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
    status,
    metrics,
    selectedBranchId,
    isRefreshing,
    errorMessage,
  ];
}
