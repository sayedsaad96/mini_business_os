import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import 'receipt_voucher_state.dart';

class ReceiptVoucherCubit extends Cubit<ReceiptVoucherState> {
  final PartyRepository _partyRepo;
  final Uuid _uuid;
  PartyTransaction? _chequeDraft;

  ReceiptVoucherCubit(this._partyRepo, [Uuid? uuid])
    : _uuid = uuid ?? const Uuid(),
      super(const ReceiptVoucherState());

  Future<void> loadInitialData({
    required String merchantId,
    String? branchId,
    String? preselectedCustomerId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));

    try {
      if (branchId == null) throw StateError(l10n('لم يتم تحديد فرع نشط', 'No active branch selected'));
      final customers = (await _partyRepo.getCustomers(merchantId: merchantId, branchId: branchId)).where((c) => !c.isWalkIn).toList();
      final accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);

      Customer? preselectedCustomer;
      if (preselectedCustomerId != null) {
        preselectedCustomer = customers
            .where((p) => p.id == preselectedCustomerId)
            .firstOrNull;
      }

      final defaultAccount = accounts.isNotEmpty
          ? accounts.firstWhere((a) => a.isDefault, orElse: () => accounts.first)
          : null;

      Money defaultAmount = Money.zero(
        currency:
            defaultAccount?.currentBalance.currency ??
            preselectedCustomer?.currentBalance.currency ??
            Currency.egp,
      );
      if (preselectedCustomer != null && preselectedCustomer.currentBalance.isPositive) {
        defaultAmount = preselectedCustomer.currentBalance;
      }

      emit(state.copyWith(
        isLoading: false,
        customers: customers,
        moneyAccounts: accounts,
        selectedCustomer: preselectedCustomer,
        selectedAccount: defaultAccount,
        amount: defaultAmount,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: l10n('تعذر تحميل البيانات: $e', 'Failed to load data: $e')));
    }
  }

  void selectCustomer(Customer? customer) {
    _chequeDraft = null;
    emit(state.copyWith(
      selectedCustomer: customer,
      amount: customer != null && customer.currentBalance.isPositive ? customer.currentBalance : state.amount,
    ));
  }

  void selectAccount(MoneyAccount? account) {
    _chequeDraft = null;
    emit(state.copyWith(selectedAccount: account, clearSelectedAccount: account == null));
  }

  void setPaymentMethod(String method) {
    _chequeDraft = null;
    emit(state.copyWith(
      paymentMethod: method,
      clearSelectedAccount: method == 'cheque' && state.selectedAccount?.type != MoneyAccountType.bank,
    ));
  }

  void setAmount(Money amount) {
    _chequeDraft = null;
    emit(state.copyWith(amount: amount));
  }

  void setReference(String ref) {
    _chequeDraft = null;
    emit(state.copyWith(referenceNumber: ref));
  }

  void setNotes(String notes) {
    _chequeDraft = null;
    emit(state.copyWith(notes: notes));
  }

  Future<bool> submitVoucher({
    required String merchantId,
    required String branchId,
  }) async {
    final draft = state;
    if (draft.isSubmitting) return false;
    if (draft.selectedCustomer == null) {
      emit(state.copyWith(errorMessage: l10n('يرجى اختيار العميل أولاً', 'Please select a customer first')));
      return false;
    }
    if (draft.selectedAccount == null) {
      emit(state.copyWith(errorMessage: l10n('يرجى اختيار الخزينة أو طريقة الدفع', 'Please select a cash account or payment method')));
      return false;
    }
    if (draft.paymentMethod == 'cheque' && draft.selectedAccount!.type != MoneyAccountType.bank) {
      emit(state.copyWith(errorMessage: l10n('يرجى اختيار حساب بنكي للشيك', 'Please select a bank account for the cheque')));
      return false;
    }
    if (draft.paymentMethod == 'cheque' && draft.referenceNumber.trim().isEmpty) {
      emit(state.copyWith(errorMessage: l10n('يرجى إدخال رقم الشيك', 'Please enter the cheque number')));
      return false;
    }
    if (!draft.amount.isPositive) {
      emit(state.copyWith(errorMessage: l10n('يرجى إدخال مبلغ صحيح أكبر من الصفر', 'Please enter a valid amount greater than zero')));
      return false;
    }

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final currency = await _partyRepo.getPaymentCurrency(merchantId);
      final tx = (draft.paymentMethod == 'cheque' ? _chequeDraft : null) ?? PartyTransaction(
        id: _uuid.v4(),
        merchantId: merchantId,
        branchId: branchId,
        partyType: PartyType.customer,
        partyId: draft.selectedCustomer!.id,
        transactionType: PartyTransactionType.paymentCollection,
        amount: Money(draft.amount.minorUnits, currency: currency),
        direction: TransactionDirection.credit,
        moneyAccountId: draft.selectedAccount!.id,
        moneyAccountName: draft.selectedAccount!.name,
        referenceId: draft.referenceNumber.isEmpty ? null : draft.referenceNumber,
        notes: draft.notes.isEmpty ? l10n('سند قبض نقدية وتحصيل', 'Cash receipt voucher') : draft.notes,
        createdAt: DateTime.now(),
      );

      if (draft.paymentMethod == 'cheque') {
        _chequeDraft = tx;
        await _partyRepo.registerCheque(tx);
      } else {
        await _partyRepo.recordPartyTransaction(tx);
      }
      emit(state.copyWith(isSubmitting: false, isSuccess: true));
      return true;
    } catch (e) {
      emit(state.copyWith(isSubmitting: false, errorMessage: l10n('فشل تسجيل سند القبض: $e', 'Failed to record receipt voucher: $e')));
      return false;
    }
  }
}
