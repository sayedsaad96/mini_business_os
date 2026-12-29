import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';

import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/payment_allocation.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import 'parties_state.dart';

class PartiesCubit extends Cubit<PartiesState> {
  final PartyRepository _partyRepo;
  String? _merchantId;
  String? _branchId;

  PartiesCubit(this._partyRepo) : super(PartiesInitial());

  Future<void> loadParties({
    String? merchantId,
    String? branchId,
    String? query,
    bool? onlyWithBalance,
    int? activeTab,
  }) async {
    _merchantId = merchantId;
    _branchId = branchId;
    emit(PartiesLoading());
    try {
      if (merchantId != null && branchId != null) {
        await _partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
      }

      if (merchantId == null || branchId == null) {
        throw StateError(l10n('لم يتم تحديد فرع نشط', 'No active branch selected'));
      }
      final customers = await _partyRepo.getCustomers(
        merchantId: merchantId,
        branchId: branchId,
        searchQuery: query,
        onlyWithBalance: onlyWithBalance,
      );

      final suppliers = await _partyRepo.getSuppliers(
        merchantId: merchantId,
        branchId: branchId,
        searchQuery: query,
        onlyWithBalance: onlyWithBalance,
      );

      customers.addAll(
        (await _partyRepo.getCustomers(
          merchantId: merchantId,
          searchQuery: query,
          onlyWithBalance: onlyWithBalance,
        )).where((c) => c.branchId == null),
      );
      suppliers.addAll(
        (await _partyRepo.getSuppliers(
          merchantId: merchantId,
          searchQuery: query,
          onlyWithBalance: onlyWithBalance,
        )).where((s) => s.branchId == null),
      );
      final accounts = await _partyRepo.getMoneyAccounts(
        merchantId: merchantId,
        branchId: branchId,
      );
      final unassignedAccounts = (await _partyRepo.getMoneyAccounts(
        merchantId: merchantId,
      )).where((account) => account.branchId == null).toList();

      final receivables = await _partyRepo.getTotalReceivables(
        merchantId: merchantId,
        branchId: branchId,
      );
      final payables = await _partyRepo.getTotalPayables(
        merchantId: merchantId,
        branchId: branchId,
      );

      emit(
        PartiesLoaded(
          customers: customers,
          suppliers: suppliers,
          moneyAccounts: accounts,
          unassignedMoneyAccounts: unassignedAccounts,
          totalReceivables: receivables,
          totalPayables: payables,
          searchQuery: query ?? '',
          filterOnlyWithBalance: onlyWithBalance ?? false,
          activeTab: activeTab ?? 0,
        ),
      );
    } catch (e) {
      emit(PartiesError(l10n('فشل تحميل بيانات الأطراف والحسابات: $e', 'Failed to load parties and accounts: $e')));
    }
  }

  void switchTab(int tabIndex) {
    final s = state;
    if (s is PartiesLoaded) {
      emit(s.copyWith(activeTab: tabIndex));
    }
  }

  Future<void> search(String query, {String? merchantId}) async {
    final s = state;
    if (s is PartiesLoaded) {
      await loadParties(
        merchantId: merchantId ?? _merchantId,
        branchId: _branchId,
        query: query,
        onlyWithBalance: s.filterOnlyWithBalance,
        activeTab: s.activeTab,
      );
    } else {
      await loadParties(
        merchantId: merchantId ?? _merchantId,
        branchId: _branchId,
        query: query,
      );
    }
  }

  Future<void> toggleBalanceFilter(
    bool onlyWithBalance, {
    String? merchantId,
  }) async {
    final s = state;
    if (s is PartiesLoaded) {
      await loadParties(
        merchantId: merchantId ?? _merchantId,
        branchId: _branchId,
        query: s.searchQuery,
        onlyWithBalance: onlyWithBalance,
        activeTab: s.activeTab,
      );
    } else {
      await loadParties(
        merchantId: merchantId ?? _merchantId,
        branchId: _branchId,
        onlyWithBalance: onlyWithBalance,
      );
    }
  }

  Future<void> saveCustomer(
    Customer customer, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    try {
      await _partyRepo.saveCustomer(
        customer,
        initialBalance: initialBalance,
        initialDirection: initialDirection,
        branchId: branchId,
      );
      await loadParties(merchantId: customer.merchantId, branchId: branchId);
    } catch (e) {
      emit(PartiesError(l10n('فشل حفظ بيانات العميل: $e', 'Failed to save customer details: $e')));
      rethrow;
    }
  }

  Future<void> saveSupplier(
    Supplier supplier, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    try {
      await _partyRepo.saveSupplier(
        supplier,
        initialBalance: initialBalance,
        initialDirection: initialDirection,
        branchId: branchId,
      );
      await loadParties(merchantId: supplier.merchantId, branchId: branchId);
    } catch (e) {
      emit(PartiesError(l10n('فشل حفظ بيانات المورد: $e', 'Failed to save supplier details: $e')));
      rethrow;
    }
  }

  Future<void> saveMoneyAccount(MoneyAccount account) async {
    try {
      await _partyRepo.saveMoneyAccount(account);
      await loadParties(
        merchantId: account.merchantId,
        branchId: account.branchId,
      );
    } catch (e) {
      emit(PartiesError(l10n('فشل حفظ بيانات الحساب النقدي: $e', 'Failed to save cash account details: $e')));
    }
  }

  Future<void> recordTransaction(
    PartyTransaction transaction, {
    String? merchantId,
    String? branchId,
    List<PaymentAllocationRequest>? allocations,
  }) async {
    try {
      await _partyRepo.recordPartyTransaction(
        transaction,
        allocations: allocations,
      );
      await loadParties(
        merchantId: merchantId ?? transaction.merchantId,
        branchId: branchId ?? transaction.branchId,
      );
      await loadPartyTransactions(transaction.partyId, transaction.partyType);
    } catch (e) {
      emit(PartiesError(l10n('فشل تسجيل الحركة المالية: $e', 'Failed to record financial transaction: $e')));
      rethrow;
    }
  }

  Future<List<PaymentTarget>> getPaymentTargets({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
  }) => _partyRepo.getPaymentTargets(
    merchantId: merchantId,
    branchId: branchId,
    partyType: partyType,
    partyId: partyId,
  );

  Future<Currency> getPaymentCurrency(String merchantId) => _partyRepo.getPaymentCurrency(merchantId);

  Future<void> createPaymentSchedule({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
    required String invoiceId,
    required List<PaymentInstallmentDraft> installments,
  }) => _partyRepo.createPaymentSchedule(
    merchantId: merchantId,
    branchId: branchId,
    partyType: partyType,
    partyId: partyId,
    invoiceId: invoiceId,
    installments: installments,
  );

  Future<void> loadPartyTransactions(
    String partyId,
    PartyType partyType,
  ) async {
    try {
      final txs = await _partyRepo.getPartyTransactions(
        partyId,
        partyType,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      final s = state;
      if (s is PartiesLoaded) {
        emit(s.copyWith(selectedPartyTransactions: txs));
      } else {
        emit(
          PartiesLoaded(
            customers: const [],
            suppliers: const [],
            moneyAccounts: const [],
            totalReceivables: Money.zero(),
            totalPayables: Money.zero(),
            selectedPartyTransactions: txs,
          ),
        );
      }
    } catch (e) {
      emit(PartiesError(l10n('فشل تحميل كشف الحساب: $e', 'Failed to load account statement: $e')));
    }
  }
}
