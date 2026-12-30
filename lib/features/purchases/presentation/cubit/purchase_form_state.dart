import 'package:equatable/equatable.dart';

import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/supplier.dart';
import '../../../products/domain/models/product.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../domain/models/purchase_cart.dart';
import '../../domain/models/purchase_invoice.dart';

enum PurchaseFormStatus { initial, loading, ready, submitting, success, failure }

enum PurchasePaymentMode {
  cash,
  credit,
  split;

  String get arabicName {
    switch (this) {
      case PurchasePaymentMode.cash:
        return 'كاش (سداد فوري)';
      case PurchasePaymentMode.credit:
        return 'آجل / شكك (على الحساب)';
      case PurchasePaymentMode.split:
        return 'دفعة ومتبقي (دفع جزئي)';
    }
  }

  String get englishName {
    switch (this) {
      case PurchasePaymentMode.cash:
        return 'Cash (Immediate)';
      case PurchasePaymentMode.credit:
        return 'Credit (On Account)';
      case PurchasePaymentMode.split:
        return 'Partial Payment';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

class PurchaseFormState extends Equatable {
  final PurchaseFormStatus status;
  final PurchaseCart cart;
  final List<Product> products;
  final List<Supplier> suppliers;
  final Supplier? selectedSupplier;
  final List<MoneyAccount> moneyAccounts;
  final MoneyAccount? selectedMoneyAccount;
  final PurchasePaymentMode paymentMode;
  final PaymentMethod paymentMethod;
  final Money paidAmount;
  final String searchQuery;
  final String? completedPurchaseId;
  final String? errorMessage;

  const PurchaseFormState({
    this.status = PurchaseFormStatus.initial,
    required this.cart,
    this.products = const [],
    this.suppliers = const [],
    this.selectedSupplier,
    this.moneyAccounts = const [],
    this.selectedMoneyAccount,
    this.paymentMode = PurchasePaymentMode.cash,
    this.paymentMethod = PaymentMethod.cash,
    this.paidAmount = const Money(0),
    this.searchQuery = '',
    this.completedPurchaseId,
    this.errorMessage,
  });

  factory PurchaseFormState.initial() {
    return PurchaseFormState(
      status: PurchaseFormStatus.initial,
      cart: PurchaseCart(),
    );
  }

  Currency get currency => cart.isNotEmpty
      ? cart.currency
      : (products.isNotEmpty
            ? products.first.purchaseCost.currency
            : (moneyAccounts.isNotEmpty
                  ? moneyAccounts.first.currentBalance.currency
                  : cart.currency));

  Money get effectivePaidAmount {
    switch (paymentMode) {
      case PurchasePaymentMode.cash:
        return cart.total;
      case PurchasePaymentMode.credit:
        return Money.zero(currency: cart.currency);
      case PurchasePaymentMode.split:
        final effective = paidAmount.isZero
            ? Money.zero(currency: cart.currency)
            : paidAmount;
        if (effective > cart.total) return cart.total;
        return effective;
    }
  }

  Money get remainingAmount {
    final remaining = cart.total - effectivePaidAmount;
    return remaining.isNegative ? Money.zero(currency: cart.currency) : remaining;
  }

  PurchasePaymentStatus get paymentStatus {
    if (cart.total.isZero) return PurchasePaymentStatus.paid;
    if (remainingAmount.isZero) return PurchasePaymentStatus.paid;
    if (effectivePaidAmount.isZero) return PurchasePaymentStatus.unpaid;
    return PurchasePaymentStatus.partiallyPaid;
  }

  List<Product> get filteredProducts {
    if (searchQuery.trim().isEmpty) return products;
    final q = searchQuery.trim().toLowerCase();
    return products.where((p) {
      final matchName = p.name.toLowerCase().contains(q);
      final matchBarcode = p.barcode?.toLowerCase().contains(q) ?? false;
      final matchSku = p.sku?.toLowerCase().contains(q) ?? false;
      return matchName || matchBarcode || matchSku;
    }).toList();
  }

  PurchaseFormState copyWith({
    PurchaseFormStatus? status,
    PurchaseCart? cart,
    List<Product>? products,
    List<Supplier>? suppliers,
    Supplier? selectedSupplier,
    bool clearSupplier = false,
    List<MoneyAccount>? moneyAccounts,
    MoneyAccount? selectedMoneyAccount,
    bool clearMoneyAccount = false,
    PurchasePaymentMode? paymentMode,
    PaymentMethod? paymentMethod,
    Money? paidAmount,
    String? searchQuery,
    String? completedPurchaseId,
    String? errorMessage,
  }) {
    return PurchaseFormState(
      status: status ?? this.status,
      cart: cart ?? this.cart,
      products: products ?? this.products,
      suppliers: suppliers ?? this.suppliers,
      selectedSupplier: clearSupplier ? null : (selectedSupplier ?? this.selectedSupplier),
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      selectedMoneyAccount: clearMoneyAccount ? null : (selectedMoneyAccount ?? this.selectedMoneyAccount),
      paymentMode: paymentMode ?? this.paymentMode,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paidAmount: paidAmount ?? this.paidAmount,
      searchQuery: searchQuery ?? this.searchQuery,
      completedPurchaseId: completedPurchaseId ?? this.completedPurchaseId,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        cart,
        products,
        suppliers,
        selectedSupplier,
        moneyAccounts,
        selectedMoneyAccount,
        paymentMode,
        paymentMethod,
        paidAmount,
        searchQuery,
        completedPurchaseId,
        errorMessage,
      ];
}
