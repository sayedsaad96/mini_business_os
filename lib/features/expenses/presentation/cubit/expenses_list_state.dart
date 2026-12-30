import '../../../../core/money/money.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/expense_category.dart';

class ExpensesListState {
  final bool isLoading;
  final List<Expense> expenses;
  final List<ExpenseCategory> customCategories;
  final Money totalAmount;
  final String? selectedCategoryId;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String? errorMessage;

  const ExpensesListState({
    this.isLoading = false,
    this.expenses = const [],
    this.customCategories = const [],
    this.totalAmount = const Money(0),
    this.selectedCategoryId,
    this.fromDate,
    this.toDate,
    this.errorMessage,
  });

  ExpensesListState copyWith({
    bool? isLoading,
    List<Expense>? expenses,
    List<ExpenseCategory>? customCategories,
    Money? totalAmount,
    String? selectedCategoryId,
    bool clearCategory = false,
    DateTime? fromDate,
    DateTime? toDate,
    String? errorMessage,
  }) {
    return ExpensesListState(
      isLoading: isLoading ?? this.isLoading,
      expenses: expenses ?? this.expenses,
      customCategories: customCategories ?? this.customCategories,
      totalAmount: totalAmount ?? this.totalAmount,
      selectedCategoryId: clearCategory
          ? null
          : (selectedCategoryId ?? this.selectedCategoryId),
      fromDate: fromDate ?? this.fromDate,
      toDate: toDate ?? this.toDate,
      errorMessage: errorMessage,
    );
  }
}
