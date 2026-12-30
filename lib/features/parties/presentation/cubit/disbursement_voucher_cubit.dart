import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/models/supplier.dart';
import '../../domain/repositories/party_repository.dart';
import 'disbursement_voucher_state.dart';

class DisbursementVoucherCubit extends Cubit<DisbursementVoucherState> {
  final PartyRepository _partyRepo;
  final Uuid _uuid;
  PartyTransaction? _chequeDraft;

  DisbursementVoucherCubit(this._partyRepo, [Uuid? uuid])
    : _uuid = uuid ?? const Uuid(),
      super(const DisbursementVoucherState());

  Future<void> loadInitialData({
    required String merchantId,
    String? branchId,
    String? preselectedSupplierId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));

    try {
      if (branchId == null) throw StateError(l10n('لم يتم تحديد فرع نشط', 'No active branch selected'));
      final suppliers = await _partyRepo.getSuppliers(merchantId: merchantId, branchId: branchId);
      final accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);

      Supplier? preselectedSupplier;
      if (preselectedSupplierId != null) {
        preselectedSupplier = suppliers
            .where((p) => p.id == preselectedSupplierId)
            .firstOrNull;
      }

      final defaultAccount = accounts.isNotEmpty
          ? accounts.firstWhere((a) => a.isDefault, orElse: () => accounts.first)
          : null;

      Money defaultAmount = Money.zero(
        currency:
            defaultAccount?.currentBalance.currency ??
            preselectedSupplier?.currentBalance.currency ??
            Currency.egp,
      );
      if (preselectedSupplier != null && preselectedSupplier.currentBalance.isPositive) {
        defaultAmount = preselectedSupplier.currentBalance;
      }

      emit(state.copyWith(
        isLoading: false,
        suppliers: suppliers,
        moneyAccounts: accounts,
        selectedSupplier: preselectedSupplier,
        selectedAccount: defaultAccount,
        amount: defaultAmount,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: l10n('تعذر تحميل البيانات: $e', 'Failed to load data: $e')));
    }
  }

  void selectSupplier(Supplier? supplier) {
    _chequeDraft = null;
    emit(state.copyWith(
      selectedSupplier: supplier,
      amount: supplier != null && supplier.currentBalance.isPositive ? supplier.currentBalance : state.amount,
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
    if (draft.selectedSupplier == null) {
      emit(state.copyWith(errorMessage: l10n('يرجى اختيار المورد أولاً', 'Please select a supplier first')));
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
        partyType: PartyType.supplier,
        partyId: draft.selectedSupplier!.id,
        transactionType: PartyTransactionType.paymentSettlement,
        amount: Money(draft.amount.minorUnits, currency: currency),
        direction: TransactionDirection.debit,
        moneyAccountId: draft.selectedAccount!.id,
        moneyAccountName: draft.selectedAccount!.name,
        referenceId: draft.referenceNumber.isEmpty ? null : draft.referenceNumber,
        notes: draft.notes.isEmpty ? l10n('سند صرف وسداد مورد', 'Supplier disbursement voucher') : draft.notes,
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
      emit(state.copyWith(isSubmitting: false, errorMessage: l10n('فشل تسجيل سند الصرف: $e', 'Failed to record disbursement voucher: $e')));
      return false;
    }
  }
}
