import '../../../parties/domain/models/money_account.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../domain/models/exchange_cart.dart';

class ExchangeState {
  final bool isLoading;
  final bool isSubmitting;
  final ExchangeCart cart;
  final PaymentMethod paymentMethod;
  final String? selectedMoneyAccountId;
  final List<MoneyAccount> moneyAccounts;
  final String? customerId;
  final String? sourceSaleId;
  final String? customerName;
  final String? errorMessage;
  final bool isSuccess;
  final String? createdSaleId;

  const ExchangeState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.cart = const ExchangeCart(),
    this.paymentMethod = PaymentMethod.cash,
    this.selectedMoneyAccountId,
    this.moneyAccounts = const [],
    this.customerId,
    this.sourceSaleId,
    this.customerName,
    this.errorMessage,
    this.isSuccess = false,
    this.createdSaleId,
  });

  ExchangeState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    ExchangeCart? cart,
    PaymentMethod? paymentMethod,
    String? selectedMoneyAccountId,
    List<MoneyAccount>? moneyAccounts,
    String? customerId,
    String? sourceSaleId,
    String? customerName,
    String? errorMessage,
    bool? isSuccess,
    String? createdSaleId,
  }) {
    return ExchangeState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      cart: cart ?? this.cart,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      selectedMoneyAccountId: selectedMoneyAccountId ?? this.selectedMoneyAccountId,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      customerId: customerId ?? this.customerId,
      sourceSaleId: sourceSaleId ?? this.sourceSaleId,
      customerName: customerName ?? this.customerName,
      errorMessage: errorMessage,
      isSuccess: isSuccess ?? this.isSuccess,
      createdSaleId: createdSaleId ?? this.createdSaleId,
    );
  }
}
