import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/money_account.dart';

class ReceiptVoucherState {
  final bool isLoading;
  final bool isSubmitting;
  final List<Customer> customers;
  final List<MoneyAccount> moneyAccounts;
  final Customer? selectedCustomer;
  final MoneyAccount? selectedAccount;
  final String paymentMethod;
  final Money amount;
  final String referenceNumber;
  final String notes;
  final String? errorMessage;
  final bool isSuccess;

  const ReceiptVoucherState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.customers = const [],
    this.moneyAccounts = const [],
    this.selectedCustomer,
    this.selectedAccount,
    this.paymentMethod = 'cash',
    this.amount = const Money(0),
    this.referenceNumber = '',
    this.notes = '',
    this.errorMessage,
    this.isSuccess = false,
  });

  ReceiptVoucherState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    List<Customer>? customers,
    List<MoneyAccount>? moneyAccounts,
    Customer? selectedCustomer,
    MoneyAccount? selectedAccount,
    bool clearSelectedAccount = false,
    String? paymentMethod,
    Money? amount,
    String? referenceNumber,
    String? notes,
    String? errorMessage,
    bool? isSuccess,
  }) {
    return ReceiptVoucherState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      customers: customers ?? this.customers,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      selectedCustomer: selectedCustomer ?? this.selectedCustomer,
      selectedAccount: clearSelectedAccount ? null : selectedAccount ?? this.selectedAccount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      amount: amount ?? this.amount,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      notes: notes ?? this.notes,
      errorMessage: errorMessage,
      isSuccess: isSuccess ?? this.isSuccess,
    );
  }
}
