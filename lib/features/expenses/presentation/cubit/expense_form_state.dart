import '../../../../core/money/money.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../domain/models/expense_category.dart';

class ExpenseFormState {
  final bool isLoading;
  final bool isSubmitting;
  final List<MoneyAccount> moneyAccounts;
  final List<ExpenseCategory> categories;
  final ExpenseCategory selectedCategory;
  final bool isCustomCategory;
  final String customCategoryName;
  final MoneyAccount? selectedAccount;
  final String paymentMethod;
  final Money amount;
  final String recipientName;
  final String receiptNumber;
  final String notes;
  final DateTime expenseDate;
  final String? errorMessage;
  final bool isSuccess;

  ExpenseFormState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.moneyAccounts = const [],
    List<ExpenseCategory>? categories,
    ExpenseCategory? selectedCategory,
    this.isCustomCategory = false,
    this.customCategoryName = '',
    this.selectedAccount,
    this.paymentMethod = 'cash',
    this.amount = const Money(0),
    this.recipientName = '',
    this.receiptNumber = '',
    this.notes = '',
    DateTime? expenseDate,
    this.errorMessage,
    this.isSuccess = false,
  })  : categories = categories ?? ExpenseCategory.standardCategories,
        selectedCategory = selectedCategory ?? ExpenseCategory.standardCategories.first,
        expenseDate = expenseDate ?? DateTime.now();

  ExpenseFormState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    List<MoneyAccount>? moneyAccounts,
    List<ExpenseCategory>? categories,
    ExpenseCategory? selectedCategory,
    bool? isCustomCategory,
    String? customCategoryName,
    MoneyAccount? selectedAccount,
    String? paymentMethod,
    Money? amount,
    String? recipientName,
    String? receiptNumber,
    String? notes,
    DateTime? expenseDate,
    String? errorMessage,
    bool? isSuccess,
  }) {
    return ExpenseFormState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      categories: categories ?? this.categories,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      isCustomCategory: isCustomCategory ?? this.isCustomCategory,
      customCategoryName: customCategoryName ?? this.customCategoryName,
      selectedAccount: selectedAccount ?? this.selectedAccount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      amount: amount ?? this.amount,
      recipientName: recipientName ?? this.recipientName,
      receiptNumber: receiptNumber ?? this.receiptNumber,
      notes: notes ?? this.notes,
      expenseDate: expenseDate ?? this.expenseDate,
      errorMessage: errorMessage,
      isSuccess: isSuccess ?? this.isSuccess,
    );
  }
}
