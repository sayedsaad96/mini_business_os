import '../../domain/models/return_enums.dart';
import '../../domain/models/return_record.dart';

class ReturnsListState {
  final bool isLoading;
  final List<ReturnRecord> returns;
  final ReturnType? selectedType;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String? errorMessage;

  const ReturnsListState({
    this.isLoading = false,
    this.returns = const [],
    this.selectedType,
    this.fromDate,
    this.toDate,
    this.errorMessage,
  });

  ReturnsListState copyWith({
    bool? isLoading,
    List<ReturnRecord>? returns,
    ReturnType? selectedType,
    DateTime? fromDate,
    DateTime? toDate,
    String? errorMessage,
  }) {
    return ReturnsListState(
      isLoading: isLoading ?? this.isLoading,
      returns: returns ?? this.returns,
      selectedType: selectedType ?? this.selectedType,
      fromDate: fromDate ?? this.fromDate,
      toDate: toDate ?? this.toDate,
      errorMessage: errorMessage,
    );
  }
}
