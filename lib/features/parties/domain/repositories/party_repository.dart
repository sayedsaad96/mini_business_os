import '../../../../core/money/money.dart';
import '../../../../core/money/currency.dart';
import '../models/customer.dart';
import '../models/supplier.dart';
import '../models/money_account.dart';
import '../models/money_transfer.dart';
import '../models/payment_allocation.dart';
import '../models/payment_cheque.dart';
import '../models/party_transaction.dart';

/// Contract for managing Customers, Suppliers, Money Accounts, and Statement of Account Ledgers.
abstract class PartyRepository {
  // Customer Operations
  Future<List<Customer>> getCustomers({
    String? merchantId,
    String? branchId,
    String? searchQuery,
    bool? onlyWithBalance,
  });

  Future<Customer?> getCustomerById(String id, {String? merchantId, String? branchId});

  Future<void> saveCustomer(
    Customer customer, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  });

  Future<void> deleteCustomer(String id, {String? merchantId, String? branchId});

  // Supplier Operations
  Future<List<Supplier>> getSuppliers({
    String? merchantId,
    String? branchId,
    String? searchQuery,
    bool? onlyWithBalance,
  });

  Future<Supplier?> getSupplierById(String id, {String? merchantId, String? branchId});

  Future<void> saveSupplier(
    Supplier supplier, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  });

  Future<void> deleteSupplier(String id, {String? merchantId, String? branchId});

  // Money Accounts Operations
  Future<List<MoneyAccount>> getMoneyAccounts({
    String? merchantId,
    String? branchId,
  });

  Future<MoneyAccount?> getMoneyAccountById(String id);

  Future<void> saveMoneyAccount(MoneyAccount account);

  // Statement of Account / Ledger Operations
  Future<void> recordPartyTransaction(PartyTransaction transaction, {
    List<PaymentAllocationRequest>? allocations,
  });

  Future<void> registerCheque(PartyTransaction voucher);

  Future<List<PaymentCheque>> getCheques({required String merchantId, required String branchId});

  Future<void> clearCheque({required String merchantId, required String branchId, required String chequeId});

  Future<void> reverseCheque({required String merchantId, required String branchId, required String chequeId});

  Future<void> cancelCheque({required String merchantId, required String branchId, required String chequeId});

  Future<List<PaymentTarget>> getPaymentTargets({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
  });

  Future<Currency> getPaymentCurrency(String merchantId);

  Future<void> createPaymentSchedule({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
    required String invoiceId,
    required List<PaymentInstallmentDraft> installments,
  });

  Future<PaymentAllocationSummary?> getPaymentAllocationSummary(String paymentId, {
    required String merchantId,
    required String branchId,
  });

  Future<List<PartyTransaction>> getPartyTransactions(
    String partyId, PartyType partyType, {String? merchantId, String? branchId}
  );

  Future<Money> getTotalReceivables({String? merchantId, String? branchId});

  Future<Money> getTotalPayables({String? merchantId, String? branchId});

  // Internal Money Transfers Operations
  Future<void> transferMoney({
    required String merchantId,
    required String branchId,
    required String fromAccountId,
    required String toAccountId,
    required Money amount,
    String? transactionId,
    String? referenceNumber,
    String? notes,
  });

  Future<List<MoneyTransfer>> getMoneyTransfers({
    String? merchantId,
    String? branchId,
  });

  // Seeds Beachhead defaults (e.g. "عميل نقدي عام" and "درج الكاشير الرئيسي")
  Future<void> seedDefaultPartiesIfEmpty(String merchantId, String branchId);
}
