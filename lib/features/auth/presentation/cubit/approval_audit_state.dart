import 'package:equatable/equatable.dart';

import '../../domain/models/approval_action.dart';
import '../../domain/models/approval_log_entry.dart';

class ApprovalAuditState extends Equatable {
  final List<ApprovalLogEntry> logs;
  final bool isLoading;
  final ApprovalActionType? selectedFilter;
  final String? errorMessage;

  const ApprovalAuditState({
    this.logs = const [],
    this.isLoading = false,
    this.selectedFilter,
    this.errorMessage,
  });

  ApprovalAuditState copyWith({
    List<ApprovalLogEntry>? logs,
    bool? isLoading,
    ApprovalActionType? selectedFilter,
    bool clearFilter = false,
    String? errorMessage,
  }) {
    return ApprovalAuditState(
      logs: logs ?? this.logs,
      isLoading: isLoading ?? this.isLoading,
      selectedFilter: clearFilter
          ? null
          : (selectedFilter ?? this.selectedFilter),
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [logs, isLoading, selectedFilter, errorMessage];
}
