import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';

abstract class PartiesState extends Equatable {
  const PartiesState();

  @override
  List<Object?> get props => [];
}

class PartiesInitial extends PartiesState {}

class PartiesLoading extends PartiesState {}

class PartiesLoaded extends PartiesState {
  final List<Customer> customers;
  final List<Supplier> suppliers;
  final List<MoneyAccount> moneyAccounts;
  final List<MoneyAccount> unassignedMoneyAccounts;
  final Money totalReceivables;
  final Money totalPayables;
  final List<PartyTransaction> selectedPartyTransactions;
  final String searchQuery;
  final bool filterOnlyWithBalance;
  final int activeTab; // 0 = Customers, 1 = Suppliers, 2 = Money Accounts

  const PartiesLoaded({
    required this.customers,
    required this.suppliers,
    required this.moneyAccounts,
    this.unassignedMoneyAccounts = const [],
    required this.totalReceivables,
    required this.totalPayables,
    this.selectedPartyTransactions = const [],
    this.searchQuery = '',
    this.filterOnlyWithBalance = false,
    this.activeTab = 0,
  });

  PartiesLoaded copyWith({
    List<Customer>? customers,
    List<Supplier>? suppliers,
    List<MoneyAccount>? moneyAccounts,
    List<MoneyAccount>? unassignedMoneyAccounts,
    Money? totalReceivables,
    Money? totalPayables,
    List<PartyTransaction>? selectedPartyTransactions,
    String? searchQuery,
    bool? filterOnlyWithBalance,
    int? activeTab,
  }) {
    return PartiesLoaded(
      customers: customers ?? this.customers,
      suppliers: suppliers ?? this.suppliers,
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      unassignedMoneyAccounts: unassignedMoneyAccounts ?? this.unassignedMoneyAccounts,
      totalReceivables: totalReceivables ?? this.totalReceivables,
      totalPayables: totalPayables ?? this.totalPayables,
      selectedPartyTransactions: selectedPartyTransactions ?? this.selectedPartyTransactions,
      searchQuery: searchQuery ?? this.searchQuery,
      filterOnlyWithBalance: filterOnlyWithBalance ?? this.filterOnlyWithBalance,
      activeTab: activeTab ?? this.activeTab,
    );
  }

  @override
  List<Object?> get props => [
        customers,
        suppliers,
        moneyAccounts,
        unassignedMoneyAccounts,
        totalReceivables,
        totalPayables,
        selectedPartyTransactions,
        searchQuery,
        filterOnlyWithBalance,
        activeTab,
      ];
}

class PartiesActionSuccess extends PartiesState {
  final String message;

  const PartiesActionSuccess(this.message);

  @override
  List<Object?> get props => [message];
}

class PartiesError extends PartiesState {
  final String message;

  const PartiesError(this.message);

  @override
  List<Object?> get props => [message];
}
