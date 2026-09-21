import 'package:equatable/equatable.dart';
import '../../domain/models/decision_item.dart';

enum DecisionInboxStatus {
  initial,
  loading,
  loaded,
  error,
}

class DecisionInboxState extends Equatable {
  final DecisionInboxStatus status;
  final List<DecisionItem> pendingDecisions;
  final List<DecisionItem> resolvedDecisions;
  final String? actionLoadingId;
  final String? errorMessage;
  final String? successMessage;

  const DecisionInboxState({
    this.status = DecisionInboxStatus.initial,
    this.pendingDecisions = const [],
    this.resolvedDecisions = const [],
    this.actionLoadingId,
    this.errorMessage,
    this.successMessage,
  });

  int get pendingCount => pendingDecisions.length;

  DecisionInboxState copyWith({
    DecisionInboxStatus? status,
    List<DecisionItem>? pendingDecisions,
    List<DecisionItem>? resolvedDecisions,
    String? actionLoadingId,
    String? errorMessage,
    String? successMessage,
    bool clearActionLoading = false,
    bool clearError = false,
    bool clearSuccess = false,
  }) {
    return DecisionInboxState(
      status: status ?? this.status,
      pendingDecisions: pendingDecisions ?? this.pendingDecisions,
      resolvedDecisions: resolvedDecisions ?? this.resolvedDecisions,
      actionLoadingId: clearActionLoading ? null : (actionLoadingId ?? this.actionLoadingId),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      successMessage: clearSuccess ? null : (successMessage ?? this.successMessage),
    );
  }

  @override
  List<Object?> get props => [
        status,
        pendingDecisions,
        resolvedDecisions,
        actionLoadingId,
        errorMessage,
        successMessage,
      ];
}
