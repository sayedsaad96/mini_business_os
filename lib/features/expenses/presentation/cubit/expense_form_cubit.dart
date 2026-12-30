import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/expense_category.dart';
import '../../domain/repositories/expense_repository.dart';
import 'expense_form_state.dart';

class ExpenseFormCubit extends Cubit<ExpenseFormState> {
  final ExpenseRepository _expenseRepo;
  final PartyRepository _partyRepo;
  final Uuid _uuid;

  ExpenseFormCubit(
    this._expenseRepo,
    this._partyRepo, [
    Uuid? uuid,
  ])  : _uuid = uuid ?? const Uuid(),
        super(ExpenseFormState());

  Future<void> loadMoneyAccounts({
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));

    try {
      final accounts = await _partyRepo.getMoneyAccounts(
        merchantId: merchantId,
        branchId: branchId,
      );
      final existingExpenses = await _expenseRepo.getExpenses(
        merchantId: merchantId,
        branchId: branchId,
      );
      final customById = <String, ExpenseCategory>{};
      for (final exp in existingExpenses) {
        final name = exp.categoryName.trim();
        if (!ExpenseCategory.isStandardId(exp.categoryId) && name.isNotEmpty) {
          customById.putIfAbsent(
            exp.categoryId,
            () => ExpenseCategory.custom(id: exp.categoryId, name: name),
          );
        }
      }
      final customCategories = customById.values.toList()
        ..sort((a, b) => a.nameArabic.compareTo(b.nameArabic));

      final defaultAccount = accounts.isNotEmpty
          ? accounts.firstWhere((a) => a.isDefault, orElse: () => accounts.first)
          : null;

      if (isClosed) return;
      emit(state.copyWith(
        isLoading: false,
        moneyAccounts: accounts,
        categories: [
          ...ExpenseCategory.standardCategories,
          ...customCategories,
        ],
        selectedAccount: defaultAccount,
      ));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'تعذر تحميل الخزائن: $e',
            'Failed to load accounts: $e',
          ),
        ),
      );
    }
  }

  void selectCategory(ExpenseCategory category) {
    if (state.isSubmitting) return;
    emit(state.copyWith(selectedCategory: category, isCustomCategory: false));
  }

  void selectCustomCategoryMode() {
    if (state.isSubmitting) return;
    emit(state.copyWith(isCustomCategory: true));
  }

  void setCustomCategoryName(String name) {
    if (state.isSubmitting) return;
    emit(state.copyWith(customCategoryName: name));
  }

  void selectAccount(MoneyAccount? account) {
    if (state.isSubmitting) return;
    emit(state.copyWith(selectedAccount: account));
  }

  void setPaymentMethod(String method) {
    if (state.isSubmitting) return;
    emit(state.copyWith(paymentMethod: method));
  }

  void setAmount(Money amount) {
    if (state.isSubmitting) return;
    emit(state.copyWith(amount: amount));
  }

  void setRecipient(String recipient) {
    if (state.isSubmitting) return;
    emit(state.copyWith(recipientName: recipient));
  }

  void setReceiptNumber(String receiptNumber) {
    if (state.isSubmitting) return;
    emit(state.copyWith(receiptNumber: receiptNumber));
  }

  void setNotes(String notes) {
    if (state.isSubmitting) return;
    emit(state.copyWith(notes: notes));
  }

  void setExpenseDate(DateTime date) {
    if (state.isSubmitting) return;
    emit(state.copyWith(expenseDate: date));
  }

  Future<bool> submitExpense({
    required String merchantId,
    required String branchId,
    Future<String?> Function(PostingApprovalRequired)? requestApproval,
  }) async {
    if (state.isSubmitting || isClosed) return false;
    if (state.selectedAccount == null) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يرجى اختيار الخزينة أو طريقة الدفع',
            'Please select a cash account or payment method',
          ),
        ),
      );
      return false;
    }
    if (!state.amount.isPositive) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يرجى إدخال مبلغ صحيح أكبر من الصفر',
            'Please enter a valid amount greater than zero',
          ),
        ),
      );
      return false;
    }

    final String categoryId;
    final String categoryName;
    if (state.isCustomCategory) {
      final trimmedName = state.customCategoryName.trim();
      if (trimmedName.isEmpty) {
        emit(
          state.copyWith(
            errorMessage: l10n(
              'يرجى إدخال اسم بند المصروف المخصص',
              'Please enter the custom expense category name',
            ),
          ),
        );
        return false;
      }
      categoryId = ExpenseCategory.buildCustomCategoryId(trimmedName);
      categoryName = trimmedName;
    } else {
      categoryId = state.selectedCategory.id;
      categoryName = ExpenseCategory.isStandardId(state.selectedCategory.id)
          ? state.selectedCategory.localizedName(AppLocaleState.isEnglish)
          : state.selectedCategory.nameArabic;
    }

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final expense = Expense(
        id: _uuid.v4(),
        merchantId: merchantId,
        branchId: branchId,
        moneyAccountId: state.selectedAccount!.id,
        moneyAccountName: state.selectedAccount!.name,
        categoryId: categoryId,
        categoryName: categoryName,
        amount: state.amount,
        paymentMethod: state.paymentMethod,
        recipientName: state.recipientName.trim().isEmpty ? null : state.recipientName.trim(),
        receiptNumber: state.receiptNumber.trim().isEmpty ? null : state.receiptNumber.trim(),
        notes: state.notes.trim().isEmpty ? null : state.notes.trim(),
        expenseDate: state.expenseDate,
        createdAt: DateTime.now(),
      );

      try {
        await _expenseRepo.recordExpense(expense);
      } on PostingApprovalRequired catch (review) {
        if (requestApproval == null) rethrow;
        final approvalId = await requestApproval(review);
        if (isClosed) return false;
        if (approvalId == null) {
          emit(state.copyWith(isSubmitting: false));
          return false;
        }
        await _expenseRepo.recordExpense(expense, approvalId: approvalId);
      }
      if (isClosed) return false;
      emit(state.copyWith(isSubmitting: false, isSuccess: true));
      return true;
    } catch (e) {
      if (isClosed) return false;
      emit(
        state.copyWith(
          isSubmitting: false,
          errorMessage: l10n(
            'فشل حفظ المصروف: $e',
            'Failed to save expense: $e',
          ),
        ),
      );
      return false;
    }
  }
}
