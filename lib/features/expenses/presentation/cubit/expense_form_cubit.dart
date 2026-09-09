import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/money/money.dart';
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

      final defaultAccount = accounts.isNotEmpty
          ? accounts.firstWhere((a) => a.isDefault, orElse: () => accounts.first)
          : null;

      emit(state.copyWith(
        isLoading: false,
        moneyAccounts: accounts,
        selectedAccount: defaultAccount,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'تعذر تحميل الخزائن: $e'));
    }
  }

  void selectCategory(ExpenseCategory category) {
    emit(state.copyWith(selectedCategory: category));
  }

  void selectAccount(MoneyAccount? account) {
    emit(state.copyWith(selectedAccount: account));
  }

  void setPaymentMethod(String method) {
    emit(state.copyWith(paymentMethod: method));
  }

  void setAmount(Money amount) {
    emit(state.copyWith(amount: amount));
  }

  void setRecipient(String recipient) {
    emit(state.copyWith(recipientName: recipient));
  }

  void setReceiptNumber(String receiptNumber) {
    emit(state.copyWith(receiptNumber: receiptNumber));
  }

  void setNotes(String notes) {
    emit(state.copyWith(notes: notes));
  }

  void setExpenseDate(DateTime date) {
    emit(state.copyWith(expenseDate: date));
  }

  Future<bool> submitExpense({
    required String merchantId,
    required String branchId,
  }) async {
    if (state.selectedAccount == null) {
      emit(state.copyWith(errorMessage: 'يرجى اختيار الخزينة أو طريقة الدفع'));
      return false;
    }
    if (state.amount <= Money.zero()) {
      emit(state.copyWith(errorMessage: 'يرجى إدخال مبلغ صحيح أكبر من الصفر'));
      return false;
    }

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final expense = Expense(
        id: _uuid.v4(),
        merchantId: merchantId,
        branchId: branchId,
        moneyAccountId: state.selectedAccount!.id,
        moneyAccountName: state.selectedAccount!.name,
        categoryId: state.selectedCategory.id,
        categoryName: state.selectedCategory.nameArabic,
        amount: state.amount,
        paymentMethod: state.paymentMethod,
        recipientName: state.recipientName.trim().isEmpty ? null : state.recipientName.trim(),
        receiptNumber: state.receiptNumber.trim().isEmpty ? null : state.receiptNumber.trim(),
        notes: state.notes.trim().isEmpty ? null : state.notes.trim(),
        expenseDate: state.expenseDate,
        createdAt: DateTime.now(),
      );

      await _expenseRepo.recordExpense(expense);
      emit(state.copyWith(isSubmitting: false, isSuccess: true));
      return true;
    } catch (e) {
      emit(state.copyWith(isSubmitting: false, errorMessage: 'فشل حفظ المصروف: $e'));
      return false;
    }
  }
}
