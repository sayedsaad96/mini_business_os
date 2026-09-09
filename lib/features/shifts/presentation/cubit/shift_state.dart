import '../../domain/models/cash_shift.dart';
import '../../domain/models/shift_summary.dart';

class ShiftState {
  final bool isLoading;
  final bool isSubmitting;
  final CashShift? activeShift;
  final ShiftSummary? summary;
  final List<CashShift> history;
  final String? errorMessage;
  final CashShift? justClosedShift;

  const ShiftState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.activeShift,
    this.summary,
    this.history = const [],
    this.errorMessage,
    this.justClosedShift,
  });

  bool get hasActiveShift => activeShift != null;

  ShiftState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    CashShift? activeShift,
    bool clearActiveShift = false,
    ShiftSummary? summary,
    bool clearSummary = false,
    List<CashShift>? history,
    String? errorMessage,
    CashShift? justClosedShift,
    bool clearJustClosedShift = false,
  }) {
    return ShiftState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      activeShift: clearActiveShift ? null : (activeShift ?? this.activeShift),
      summary: clearSummary ? null : (summary ?? this.summary),
      history: history ?? this.history,
      errorMessage: errorMessage,
      justClosedShift: clearJustClosedShift ? null : (justClosedShift ?? this.justClosedShift),
    );
  }
}
