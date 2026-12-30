import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_item_record.dart';

class ReturnState {
  final bool isLoading;
  final bool isSubmitting;
  final String? sourceInvoiceNumber;
  final String? sourceInvoiceId;
  final String? partyId;
  final String? partyName;
  final List<ReturnItemRecord> items;
  final ReturnType returnType;
  final RefundMethod refundMethod;
  final String? selectedMoneyAccountId;
  final List<MoneyAccount> moneyAccounts;
  final String? notes;
  final String? errorMessage;
  final bool isSuccess;
  final String? createdReturnId;

  const ReturnState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.sourceInvoiceNumber,
    this.sourceInvoiceId,
    this.partyId,
    this.partyName,
    this.items = const [],
    this.returnType = ReturnType.saleReturn,
    this.refundMethod = RefundMethod.cash,
    this.selectedMoneyAccountId,
    this.moneyAccounts = const [],
    this.notes,
    this.errorMessage,
    this.isSuccess = false,
    this.createdReturnId,
  });

  Currency get currency => items.isNotEmpty
      ? items.first.totalAmount.currency
      : (moneyAccounts.isNotEmpty
            ? moneyAccounts.first.currentBalance.currency
            : Currency.egp);

  Money get subtotal =>
      items.fold(Money.zero(currency: currency), (sum, item) => sum + item.totalAmount);
  Money get taxAmount => items.fold(
    Money.zero(currency: currency),
    (sum, item) => sum + (item.taxAmount ?? Money.zero(currency: currency)),
  );
  Money get totalAmount => subtotal + taxAmount;

  ReturnState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    String? sourceInvoiceNumber,
    String? sourceInvoiceId,
    String? partyId,
    String? partyName,
    List<ReturnItemRecord>? items,
    ReturnType? returnType,
    RefundMethod? refundMethod,
    String? selectedMoneyAccountId,
    List<MoneyAccount>? moneyAccounts,
    String? notes,
    String? errorMessage,
    bool? isSuccess,
    String? createdReturnId,
  }) {
    return ReturnState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      sourceInvoiceNumber: sourceInvoiceNumber ?? this.sourceInvoiceNumber,
      sourceInvoiceId: sourceInvoiceId ?? this.sourceInvoiceId,
      partyId: partyId ?? this.partyId,
      partyName: partyName ?? this.partyName,
      items: items ?? this.items,
      returnType: returnType ?? this.returnType,
      refundMethod: refundMethod ?? this.refundMethod,
      selectedMoneyAccountId: selectedMoneyAccountId ?? this.selectedMoneyAccountId,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      notes: notes ?? this.notes,
      errorMessage: errorMessage,
      isSuccess: isSuccess ?? this.isSuccess,
      createdReturnId: createdReturnId ?? this.createdReturnId,
    );
  }
}
