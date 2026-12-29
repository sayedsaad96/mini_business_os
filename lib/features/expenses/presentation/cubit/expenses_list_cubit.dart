import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/repositories/expense_repository.dart';
import 'expenses_list_state.dart';

class ExpensesListCubit extends Cubit<ExpensesListState> {
  final ExpenseRepository _expenseRepo;
  String? _merchantId;
  String? _branchId;

  ExpensesListCubit(this._expenseRepo) : super(const ExpensesListState());

  Future<void> loadExpenses({
    String? merchantId,
    String? branchId,
    String? categoryId,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    if (merchantId != null) _merchantId = merchantId;
    if (branchId != null) _branchId = branchId;

    emit(state.copyWith(
      isLoading: true,
      errorMessage: null,
      selectedCategoryId: categoryId,
      fromDate: fromDate,
      toDate: toDate,
    ));

    try {
      final expenses = await _expenseRepo.getExpenses(
        merchantId: _merchantId,
        branchId: _branchId,
        categoryId: categoryId ?? state.selectedCategoryId,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
      );

      final total = await _expenseRepo.getTotalExpenses(
        merchantId: _merchantId,
        branchId: _branchId,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
      );

      emit(state.copyWith(
        isLoading: false,
        expenses: expenses,
        totalAmount: total,
      ));
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'تعذر تحميل قائمة المصروفات: $e',
            'Failed to load expenses: $e',
          ),
        ),
      );
    }
  }

  Future<void> filterByCategory(String? categoryId) async {
    await loadExpenses(categoryId: categoryId);
  }

  Future<void> filterByDateRange(DateTime? from, DateTime? to) async {
    await loadExpenses(fromDate: from, toDate: to);
  }

  Future<void> deleteExpense(String id) async {
    try {
      await _expenseRepo.deleteExpense(id);
      await loadExpenses();
    } catch (e) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'فشل حذف المصروف: $e',
            'Failed to delete expense: $e',
          ),
        ),
      );
    }
  }
}
