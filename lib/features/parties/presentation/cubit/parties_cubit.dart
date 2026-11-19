import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import 'parties_state.dart';

class PartiesCubit extends Cubit<PartiesState> {
  final PartyRepository _partyRepo;

  PartiesCubit(this._partyRepo) : super(PartiesInitial());

  Future<void> loadParties({
    String? merchantId,
    String? branchId,
    String? query,
    bool? onlyWithBalance,
    int? activeTab,
  }) async {
    emit(PartiesLoading());
    try {
      if (merchantId != null && branchId != null) {
        await _partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
      }

      final customers = await _partyRepo.getCustomers(
        merchantId: merchantId,
        searchQuery: query,
        onlyWithBalance: onlyWithBalance,
      );

      final suppliers = await _partyRepo.getSuppliers(
        merchantId: merchantId,
        searchQuery: query,
        onlyWithBalance: onlyWithBalance,
      );

      final accounts = await _partyRepo.getMoneyAccounts(
        merchantId: merchantId,
        branchId: branchId,
      );
      final unassignedAccounts = merchantId == null || branchId == null
          ? const <MoneyAccount>[]
          : (await _partyRepo.getMoneyAccounts(merchantId: merchantId))
              .where((account) => account.branchId == null)
              .toList();

      final receivables = await _partyRepo.getTotalReceivables(merchantId: merchantId);
      final payables = await _partyRepo.getTotalPayables(merchantId: merchantId);

      emit(PartiesLoaded(
        customers: customers,
        suppliers: suppliers,
        moneyAccounts: accounts,
        unassignedMoneyAccounts: unassignedAccounts,
        totalReceivables: receivables,
        totalPayables: payables,
        searchQuery: query ?? '',
        filterOnlyWithBalance: onlyWithBalance ?? false,
        activeTab: activeTab ?? 0,
      ));
    } catch (e) {
      emit(PartiesError('فشل تحميل بيانات الأطراف والحسابات: $e'));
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
        merchantId: merchantId,
        query: query,
        onlyWithBalance: s.filterOnlyWithBalance,
        activeTab: s.activeTab,
      );
    } else {
      await loadParties(merchantId: merchantId, query: query);
    }
  }

  Future<void> toggleBalanceFilter(bool onlyWithBalance, {String? merchantId}) async {
    final s = state;
    if (s is PartiesLoaded) {
      await loadParties(
        merchantId: merchantId,
        query: s.searchQuery,
        onlyWithBalance: onlyWithBalance,
        activeTab: s.activeTab,
      );
    } else {
      await loadParties(merchantId: merchantId, onlyWithBalance: onlyWithBalance);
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
      emit(PartiesError('فشل حفظ بيانات العميل: $e'));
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
      emit(PartiesError('فشل حفظ بيانات المورد: $e'));
    }
  }

  Future<void> saveMoneyAccount(MoneyAccount account) async {
    try {
      await _partyRepo.saveMoneyAccount(account);
      await loadParties(merchantId: account.merchantId, branchId: account.branchId);
    } catch (e) {
      emit(PartiesError('فشل حفظ بيانات الحساب النقدي: $e'));
    }
  }

  Future<void> recordTransaction(
    PartyTransaction transaction, {
    String? merchantId,
    String? branchId,
  }) async {
    try {
      await _partyRepo.recordPartyTransaction(transaction);
      await loadParties(merchantId: merchantId ?? transaction.merchantId, branchId: branchId ?? transaction.branchId);
      await loadPartyTransactions(transaction.partyId, transaction.partyType);
    } catch (e) {
      emit(PartiesError('فشل تسجيل الحركة المالية: $e'));
    }
  }

  Future<void> loadPartyTransactions(String partyId, PartyType partyType) async {
    try {
      final txs = await _partyRepo.getPartyTransactions(partyId, partyType);
      final s = state;
      if (s is PartiesLoaded) {
        emit(s.copyWith(selectedPartyTransactions: txs));
      } else {
        emit(PartiesLoaded(
          customers: const [],
          suppliers: const [],
          moneyAccounts: const [],
          totalReceivables: Money.zero(),
          totalPayables: Money.zero(),
          selectedPartyTransactions: txs,
        ));
      }
    } catch (e) {
      emit(PartiesError('فشل تحميل كشف الحساب: $e'));
    }
  }
}
