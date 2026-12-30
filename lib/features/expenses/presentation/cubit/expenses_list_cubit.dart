import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/expense_category.dart';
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
    bool clearCategory = false,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    if (merchantId != null) _merchantId = merchantId;
    if (branchId != null) _branchId = branchId;

    final effectiveCategoryId = clearCategory
        ? null
        : (categoryId ?? state.selectedCategoryId);
    final effectiveFrom = fromDate ?? state.fromDate;
    final effectiveTo = toDate ?? state.toDate;

    emit(state.copyWith(
      isLoading: true,
      errorMessage: null,
      selectedCategoryId: effectiveCategoryId,
      clearCategory: clearCategory,
      fromDate: effectiveFrom,
      toDate: effectiveTo,
    ));

    try {
      final expenses = await _expenseRepo.getExpenses(
        merchantId: _merchantId,
        branchId: _branchId,
        categoryId: effectiveCategoryId,
        fromDate: effectiveFrom,
        toDate: effectiveTo,
      );

      final List<ExpenseCategory> customCategories;
      if (effectiveCategoryId == null) {
        customCategories = _extractCustomCategories(expenses);
      } else if (state.customCategories.isNotEmpty) {
        customCategories = state.customCategories;
      } else {
        final allExpenses = await _expenseRepo.getExpenses(
          merchantId: _merchantId,
          branchId: _branchId,
          fromDate: effectiveFrom,
          toDate: effectiveTo,
        );
        customCategories = _extractCustomCategories(allExpenses);
      }

      final total = await _expenseRepo.getTotalExpenses(
        merchantId: _merchantId,
        branchId: _branchId,
        fromDate: effectiveFrom,
        toDate: effectiveTo,
      );

      emit(state.copyWith(
        isLoading: false,
        expenses: expenses,
        customCategories: customCategories,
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

  List<ExpenseCategory> _extractCustomCategories(List<Expense> expenses) {
    final byId = <String, ExpenseCategory>{};
    for (final exp in expenses) {
      final name = exp.categoryName.trim();
      if (!ExpenseCategory.isStandardId(exp.categoryId) && name.isNotEmpty) {
        byId.putIfAbsent(
          exp.categoryId,
          () => ExpenseCategory.custom(id: exp.categoryId, name: name),
        );
      }
    }
    return byId.values.toList()
      ..sort((a, b) => a.nameArabic.compareTo(b.nameArabic));
  }

  Future<void> filterByCategory(String? categoryId) async {
    await loadExpenses(
      categoryId: categoryId,
      clearCategory: categoryId == null,
    );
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
