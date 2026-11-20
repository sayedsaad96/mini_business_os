import '../../../../core/money/money.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/supplier.dart';

class DisbursementVoucherState {
  final bool isLoading;
  final bool isSubmitting;
  final List<Supplier> suppliers;
  final List<MoneyAccount> moneyAccounts;
  final Supplier? selectedSupplier;
  final MoneyAccount? selectedAccount;
  final String paymentMethod;
  final Money amount;
  final String referenceNumber;
  final String notes;
  final String? errorMessage;
  final bool isSuccess;

  const DisbursementVoucherState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.suppliers = const [],
    this.moneyAccounts = const [],
    this.selectedSupplier,
    this.selectedAccount,
    this.paymentMethod = 'cash',
    this.amount = const Money(0),
    this.referenceNumber = '',
    this.notes = '',
    this.errorMessage,
    this.isSuccess = false,
  });

  DisbursementVoucherState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    List<Supplier>? suppliers,
    List<MoneyAccount>? moneyAccounts,
    Supplier? selectedSupplier,
    MoneyAccount? selectedAccount,
    bool clearSelectedAccount = false,
    String? paymentMethod,
    Money? amount,
    String? referenceNumber,
    String? notes,
    String? errorMessage,
    bool? isSuccess,
  }) {
    return DisbursementVoucherState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      suppliers: suppliers ?? this.suppliers,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      selectedSupplier: selectedSupplier ?? this.selectedSupplier,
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
