import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/money_transfer.dart';
import '../../domain/models/payment_allocation.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import '../services/payment_allocator.dart';

class PartyRepositoryImpl implements PartyRepository {
  final AppDatabase _db;
  static const _uuid = Uuid();

  PartyRepositoryImpl(this._db);

  // ==========================================
  // CUSTOMER OPERATIONS
  // ==========================================

  @override
  Future<List<Customer>> getCustomers({
    String? merchantId,
    String? branchId,
    String? searchQuery,
    bool? onlyWithBalance,
  }) async {
    var query = _db.select(_db.customers);

    if (merchantId != null) {
      query = query..where((c) => c.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((c) => c.branchId.equals(branchId));

    query = query..where((c) => c.isActive.equals(true));

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = '%${searchQuery.trim().toLowerCase()}%';
      query = query..where((c) => c.name.lower().like(q) | c.phone.like(q));
    }

    if (onlyWithBalance == true) {
      query = query..where((c) => c.currentBalance.equals(0).not());
    }

    query = query..orderBy([(c) => OrderingTerm.asc(c.name)]);

    final entries = await query.get();
    return entries.map(_mapCustomerEntryToDomain).toList();
  }

  @override
  Future<Customer?> getCustomerById(
    String id, {String? merchantId, String? branchId}
  ) async {
    final query = _db.select(_db.customers)..where((c) => c.id.equals(id));
    if (merchantId != null) query.where((c) => c.merchantId.equals(merchantId));
    if (branchId != null) query.where((c) => c.branchId.equals(branchId));
    final entry = await query.getSingleOrNull();
    return entry != null ? _mapCustomerEntryToDomain(entry) : null;
  }

  @override
  Future<void> saveCustomer(
    Customer customer, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    await _db.transaction(() async {
      final ownerBranch = _ownerBranch(branchId, customer.branchId);
      await BranchParties(_db).requireBranch(customer.merchantId, ownerBranch);
      final existing = await (_db.select(_db.customers)..where((c) => c.id.equals(customer.id))).getSingleOrNull();
      if (customer.isWalkIn || customer.id == 'cust-general-cash' || existing?.isWalkIn == true ||
          (existing != null && (existing.merchantId != customer.merchantId ||
              existing.branchId != ownerBranch))) {
        throw StateError('العميل غير متاح للتعديل في هذا الفرع');
      }

      if (existing != null) {
        await (_db.update(_db.customers)..where((c) => c.id.equals(customer.id))).write(
          CustomersCompanion(
            name: Value(customer.name),
            phone: Value(customer.phone),
            address: Value(customer.address),
            notes: Value(customer.notes),
            creditLimit: Value(customer.creditLimit?.minorUnits),
            isActive: Value(customer.isActive),
            updatedAt: Value(DateTime.now()),
          ),
        );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'update',
                payload: jsonEncode({'id': customer.id, 'branchId': ownerBranch,
                  'name': customer.name, 'phone': customer.phone ?? ''}),
                createdAt: DateTime.now(),
              ),
            );
      } else {
        var signedOpening = customer.openingBalance.minorUnits;
        if (initialBalance != null && initialBalance > Money.zero()) {
          final isCredit = initialDirection == TransactionDirection.credit;
          signedOpening = isCredit ? -initialBalance.minorUnits : initialBalance.minorUnits;
        }

        await _db.into(_db.customers).insert(
              CustomersCompanion.insert(
                id: customer.id,
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                name: customer.name,
                phone: Value(customer.phone),
                address: Value(customer.address),
                notes: Value(customer.notes),
                creditLimit: Value(customer.creditLimit?.minorUnits),
                openingBalance: Value(signedOpening),
                currentBalance: Value(signedOpening),
                isActive: Value(customer.isActive),
                createdAt: Value(customer.createdAt),
                updatedAt: Value(customer.updatedAt),
              ),
            );

        if (signedOpening != 0) {
          final isDebit = signedOpening > 0;
          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: customer.merchantId,
                  branchId: ownerBranch,
                  partyType: 'customer',
                  partyId: customer.id,
                  transactionType: 'opening_balance',
                  amount: signedOpening.abs(),
                  direction: isDebit ? 'debit' : 'credit',
                  notes: const Value('رصيد افتتاحي أولي للعميل'),
                  createdAt: Value(customer.createdAt),
                ),
              );
        }

        await _db.into(_db.auditLogs).insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                userId: const Value('system'),
                action: 'customer_created',
                entityType: 'customer',
                entityId: customer.id,
                detailsJson: Value(jsonEncode({'name': customer.name, 'balance': signedOpening})),
              ),
            );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'insert',
                payload: jsonEncode({'id': customer.id, 'branchId': ownerBranch,
                  'name': customer.name, 'phone': customer.phone ?? ''}),
                createdAt: customer.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteCustomer(
    String id, {String? merchantId, String? branchId}
  ) => _db.transaction(() async {
    if (merchantId == null || branchId == null) {
      throw StateError('حدّد فرع العميل قبل إيقافه');
    }
    final customer = await BranchParties(_db).customer(merchantId, branchId, id);
    if (customer.isWalkIn) throw StateError('العميل النقدي العام لا يمكن إيقافه');
    await (_db.update(_db.customers)..where((c) => c.id.equals(id))).write(
      CustomersCompanion(
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  });

  // ==========================================
  // SUPPLIER OPERATIONS
  // ==========================================

  @override
  Future<List<Supplier>> getSuppliers({
    String? merchantId,
    String? branchId,
    String? searchQuery,
    bool? onlyWithBalance,
  }) async {
    var query = _db.select(_db.suppliers);

    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));

    query = query..where((s) => s.isActive.equals(true));

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = '%${searchQuery.trim().toLowerCase()}%';
      query = query..where((s) => s.name.lower().like(q) | s.phone.like(q) | s.contactPerson.like(q));
    }

    if (onlyWithBalance == true) {
      query = query..where((s) => s.currentBalance.equals(0).not());
    }

    query = query..orderBy([(s) => OrderingTerm.asc(s.name)]);

    final entries = await query.get();
    return entries.map(_mapSupplierEntryToDomain).toList();
  }

  @override
  Future<Supplier?> getSupplierById(
    String id, {String? merchantId, String? branchId}
  ) async {
    final query = _db.select(_db.suppliers)..where((s) => s.id.equals(id));
    if (merchantId != null) query.where((s) => s.merchantId.equals(merchantId));
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));
    final entry = await query.getSingleOrNull();
    return entry != null ? _mapSupplierEntryToDomain(entry) : null;
  }

  @override
  Future<void> saveSupplier(
    Supplier supplier, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    await _db.transaction(() async {
      final ownerBranch = _ownerBranch(branchId, supplier.branchId);
      await BranchParties(_db).requireBranch(supplier.merchantId, ownerBranch);
      final existing = await (_db.select(_db.suppliers)..where((s) => s.id.equals(supplier.id))).getSingleOrNull();
      if (existing != null && (existing.merchantId != supplier.merchantId ||
          existing.branchId != ownerBranch)) {
        throw StateError('المورد غير متاح للتعديل في هذا الفرع');
      }

      if (existing != null) {
        await (_db.update(_db.suppliers)..where((s) => s.id.equals(supplier.id))).write(
          SuppliersCompanion(
            name: Value(supplier.name),
            phone: Value(supplier.phone),
            address: Value(supplier.address),
            contactPerson: Value(supplier.contactPerson),
            notes: Value(supplier.notes),
            isActive: Value(supplier.isActive),
            updatedAt: Value(DateTime.now()),
          ),
        );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'update',
                payload: jsonEncode({'id': supplier.id, 'branchId': ownerBranch,
                  'name': supplier.name, 'phone': supplier.phone ?? ''}),
                createdAt: DateTime.now(),
              ),
            );
      } else {
        var signedOpening = supplier.openingBalance.minorUnits;
        if (initialBalance != null && initialBalance > Money.zero()) {
          // For supplier, default credit is payable (we owe supplier). Debit is advance credit (supplier owes us).
          final isDebit = initialDirection == TransactionDirection.debit;
          signedOpening = isDebit ? -initialBalance.minorUnits : initialBalance.minorUnits;
        }

        await _db.into(_db.suppliers).insert(
              SuppliersCompanion.insert(
                id: supplier.id,
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                name: supplier.name,
                phone: Value(supplier.phone),
                address: Value(supplier.address),
                contactPerson: Value(supplier.contactPerson),
                notes: Value(supplier.notes),
                openingBalance: Value(signedOpening),
                currentBalance: Value(signedOpening),
                isActive: Value(supplier.isActive),
                createdAt: Value(supplier.createdAt),
                updatedAt: Value(supplier.updatedAt),
              ),
            );

        if (signedOpening != 0) {
          final isDebit = signedOpening < 0;
          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: supplier.merchantId,
                  branchId: ownerBranch,
                  partyType: 'supplier',
                  partyId: supplier.id,
                  transactionType: 'opening_balance',
                  amount: signedOpening.abs(),
                  direction: isDebit ? 'debit' : 'credit',
                  notes: const Value('رصيد افتتاحي أولي للمورد'),
                  createdAt: Value(supplier.createdAt),
                ),
              );
        }

        await _db.into(_db.auditLogs).insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                userId: const Value('system'),
                action: 'supplier_created',
                entityType: 'supplier',
                entityId: supplier.id,
                detailsJson: Value(jsonEncode({'name': supplier.name, 'balance': signedOpening})),
              ),
            );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'insert',
                payload: jsonEncode({'id': supplier.id, 'branchId': ownerBranch,
                  'name': supplier.name, 'phone': supplier.phone ?? ''}),
                createdAt: supplier.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteSupplier(
    String id, {String? merchantId, String? branchId}
  ) => _db.transaction(() async {
    if (merchantId == null || branchId == null) {
      throw StateError('حدّد فرع المورد قبل إيقافه');
    }
    await BranchParties(_db).supplier(merchantId, branchId, id);
    await (_db.update(_db.suppliers)..where((s) => s.id.equals(id))).write(
      SuppliersCompanion(
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  });

  String _ownerBranch(String? requested, String? storedInProfile) {
    final branch = requested ?? storedInProfile;
    if (branch == null || (storedInProfile != null && storedInProfile != branch)) {
      throw StateError('حدّد فرعًا واحدًا صحيحًا للطرف');
    }
    return branch;
  }

  // ==========================================
  // MONEY ACCOUNTS OPERATIONS
  // ==========================================

  @override
  Future<List<MoneyAccount>> getMoneyAccounts({String? merchantId, String? branchId}) async {
    var query = _db.select(_db.moneyAccounts);

    if (merchantId != null) {
      query = query..where((m) => m.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query = query..where((m) => m.branchId.equals(branchId));
    }

    query = query..where((m) => m.isActive.equals(true));

    query = query..orderBy([(m) => OrderingTerm.asc(m.name)]);

    final entries = await query.get();
    return entries.map(_mapMoneyAccountEntryToDomain).toList();
  }

  @override
  Future<MoneyAccount?> getMoneyAccountById(String id) async {
    final entry = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(id))).getSingleOrNull();
    return entry != null ? _mapMoneyAccountEntryToDomain(entry) : null;
  }

  @override
  Future<void> saveMoneyAccount(MoneyAccount account) => _db.transaction(() async {
    final existing = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).getSingleOrNull();

    if (existing != null) {
      if (existing.merchantId != account.merchantId ||
          existing.branchId != account.branchId ||
          existing.openingBalance != account.openingBalance.minorUnits) {
        throw StateError('ملكية الحساب ورصيده الافتتاحي ثابتان بعد الإنشاء');
      }
      await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).write(
        MoneyAccountsCompanion(
          name: Value(account.name),
          type: Value(account.type.toDbString()),
          isDefault: Value(account.isDefault),
          isActive: Value(account.isActive),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      final branchId = account.branchId;
      if (branchId == null || account.openingBalance != account.currentBalance) {
        throw ArgumentError('الحساب الجديد يحتاج فرعًا ورصيدًا افتتاحيًا واضحًا');
      }
      await _db.into(_db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: account.id,
              merchantId: account.merchantId,
              branchId: Value(account.branchId),
              name: account.name,
              type: account.type.toDbString(),
              openingBalance: Value(account.openingBalance.minorUnits),
              currentBalance: const Value(0),
              isDefault: Value(account.isDefault),
              isActive: Value(account.isActive),
              createdAt: Value(account.createdAt),
              updatedAt: Value(account.updatedAt),
            ),
          );
      await MoneyAccountLedger(_db).post(
        merchantId: account.merchantId, branchId: branchId, accountId: account.id,
        transactionId: account.id, kind: 'opening',
        signedAmount: account.openingBalance.minorUnits,
        currency: account.openingBalance.currency.code, effectiveAt: account.createdAt,
      );
    }
  });

  // ==========================================
  // STATEMENT OF ACCOUNT / LEDGER OPERATIONS
  // ==========================================

  @override
  Future<void> recordPartyTransaction(PartyTransaction transaction, {
    List<PaymentAllocationRequest>? allocations,
  }) async {
    if (!transaction.amount.isPositive) throw ArgumentError('مبلغ السند يجب أن يكون موجبًا');
    final type = transaction.transactionType;
    final voucher = type == PartyTransactionType.paymentCollection || type == PartyTransactionType.paymentSettlement;
    final receipt = transaction.partyType == PartyType.customer &&
        type == PartyTransactionType.paymentCollection && transaction.direction == TransactionDirection.credit;
    final payment = transaction.partyType == PartyType.supplier &&
        type == PartyTransactionType.paymentSettlement && transaction.direction == TransactionDirection.debit;
    if ((voucher || transaction.moneyAccountId != null || allocations != null) && !receipt && !payment) {
      throw ArgumentError('اتجاه السند ونوعه لا يناسبان حركة الدفع');
    }
    final requested = allocations == null ? null : List<PaymentAllocationRequest>.of(allocations, growable: false);
    final requestHash = voucher ? _paymentRequestHash(transaction, requested) : null;
    await _db.transaction(() async {
      final parties = BranchParties(_db);
      final allocator = PaymentAllocator(_db);
      if (requestHash != null) {
        if (transaction.id.trim().isEmpty || transaction.amount.currency != await allocator.currencyFor(transaction.merchantId)) {
          throw StateError('مرجع السند أو عملته غير صالحين للنشاط');
        }
        final existing = await (_db.select(_db.partyTransactions)..where((row) => row.id.equals(transaction.id)))
            .getSingleOrNull();
        if (existing != null) {
          if (existing.paymentRequestHash == requestHash) return;
          throw StateError('مرجع السند سبق استخدامه لعملية مختلفة');
        }
      }
      // 1. Insert transaction into party_transactions
      await _db.into(_db.partyTransactions).insert(
            PartyTransactionsCompanion.insert(
              id: transaction.id,
              merchantId: transaction.merchantId,
              branchId: transaction.branchId,
              partyType: transaction.partyType.toDbString(),
              partyId: transaction.partyId,
              transactionType: transaction.transactionType.toDbString(),
              amount: transaction.amount.minorUnits,
              direction: transaction.direction.toDbString(),
              moneyAccountId: Value(transaction.moneyAccountId),
              referenceId: Value(transaction.referenceId),
              notes: Value(transaction.notes),
              createdAt: Value(transaction.createdAt),
              paymentRequestHash: Value(requestHash),
            ),
          );

      final deltaUnits = transaction.amount.minorUnits;

      // 2. Update Party Balance
      if (transaction.partyType == PartyType.customer) {
        final customer = await parties.customer(
          transaction.merchantId, transaction.branchId, transaction.partyId,
        );
        if (customer.isWalkIn) throw StateError('العميل النقدي العام لا يقبل حركة على حسابه');
        // For customer: debit (+) increases debt, credit (-) decreases debt (payment/collection)
        final newBalance = MoneyAccountLedger.checkedMinorUnits(
          BigInt.from(customer.currentBalance) + BigInt.from(
            transaction.direction == TransactionDirection.debit ? deltaUnits : -deltaUnits,
          ),
        );

        await (_db.update(_db.customers)..where((c) => c.id.equals(transaction.partyId))).write(
          CustomersCompanion(
            currentBalance: Value(newBalance),
            updatedAt: Value(DateTime.now()),
          ),
        );
      } else {
        final supplier = await parties.supplier(
          transaction.merchantId, transaction.branchId, transaction.partyId,
        );
        // For supplier: credit (+) increases payable, debit (-) decreases payable (settlement/payment)
        final newBalance = MoneyAccountLedger.checkedMinorUnits(
          BigInt.from(supplier.currentBalance) + BigInt.from(
            transaction.direction == TransactionDirection.credit ? deltaUnits : -deltaUnits,
          ),
        );

        await (_db.update(_db.suppliers)..where((s) => s.id.equals(transaction.partyId))).write(
          SuppliersCompanion(
            currentBalance: Value(newBalance),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      // 3. Update Money Account Balance if targeted
      if (transaction.moneyAccountId != null) {
        await MoneyAccountLedger(_db).post(
          merchantId: transaction.merchantId, branchId: transaction.branchId,
          accountId: transaction.moneyAccountId!, transactionId: transaction.id,
          kind: receipt ? 'customer_receipt' : 'supplier_payment',
          signedAmount: receipt ? deltaUnits : -deltaUnits,
          currency: transaction.amount.currency.code, effectiveAt: transaction.createdAt,
        );
      }
      if (voucher) {
        await allocator.allocate((merchantId: transaction.merchantId, branchId: transaction.branchId,
          partyType: transaction.partyType, partyId: transaction.partyId), transaction, requested);
      }

      // 4. Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: transaction.merchantId,
              branchId: Value(transaction.branchId),
              userId: const Value('system'),
              action: 'party_transaction_recorded',
              entityType: transaction.partyType.toDbString(),
              entityId: transaction.partyId,
              detailsJson: Value(
                '{"type":"${transaction.transactionType.toDbString()}","amount":${transaction.amount.minorUnits},"direction":"${transaction.direction.toDbString()}"}',
              ),
            ),
          );
    });
  }

  String _paymentRequestHash(PartyTransaction voucher, List<PaymentAllocationRequest>? allocations) {
    final selections = allocations?.map((entry) => jsonEncode([
      entry.invoiceId, entry.installmentId, entry.amount.minorUnits,
      entry.amount.currency.code, entry.amount.currency.decimalDigits,
    ])).toList()?..sort();
    final request = jsonEncode([
      voucher.id, voucher.merchantId, voucher.branchId, voucher.partyType.name, voucher.partyId,
      voucher.transactionType.name, voucher.direction.name, voucher.amount.minorUnits,
      voucher.amount.currency.code, voucher.moneyAccountId, voucher.referenceId, voucher.notes,
      voucher.createdAt.toUtc().microsecondsSinceEpoch, selections,
    ]);
    return sha256.convert(utf8.encode(request)).toString();
  }

  @override
  Future<List<PaymentTarget>> getPaymentTargets({
    required String merchantId, required String branchId, required PartyType partyType, required String partyId,
  }) => PaymentAllocator(_db).targets((merchantId: merchantId, branchId: branchId, partyType: partyType, partyId: partyId));

  @override
  Future<Currency> getPaymentCurrency(String merchantId) => PaymentAllocator(_db).currencyFor(merchantId);

  @override
  Future<void> createPaymentSchedule({
    required String merchantId, required String branchId, required PartyType partyType, required String partyId,
    required String invoiceId, required List<PaymentInstallmentDraft> installments,
  }) => PaymentAllocator(_db).createSchedule(
    (merchantId: merchantId, branchId: branchId, partyType: partyType, partyId: partyId), invoiceId,
    List<PaymentInstallmentDraft>.of(installments, growable: false),
  );

  @override
  Future<PaymentAllocationSummary?> getPaymentAllocationSummary(String paymentId, {
    required String merchantId, required String branchId,
  }) => PaymentAllocator(_db).summary(paymentId, merchantId, branchId);

  @override
  Future<List<PartyTransaction>> getPartyTransactions(
    String partyId, PartyType partyType, {String? merchantId, String? branchId}
  ) async {
    final query = _db.select(_db.partyTransactions)
      ..where((t) => t.partyId.equals(partyId) & t.partyType.equals(partyType.toDbString()))
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    if (merchantId != null) query.where((t) => t.merchantId.equals(merchantId));
    if (branchId != null) query.where((t) => t.branchId.equals(branchId));

    final entries = await query.get();

    // Map and attach moneyAccountName if available
    final List<PartyTransaction> result = [];
    for (final entry in entries) {
      String? accountName;
      if (entry.moneyAccountId != null) {
        final acc = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(entry.moneyAccountId!))).getSingleOrNull();
        accountName = acc?.name;
      }

      result.add(
        PartyTransaction(
          id: entry.id,
          merchantId: entry.merchantId,
          branchId: entry.branchId,
          partyType: PartyType.fromString(entry.partyType),
          partyId: entry.partyId,
          transactionType: PartyTransactionType.fromString(entry.transactionType),
          amount: Money(entry.amount),
          direction: TransactionDirection.fromString(entry.direction),
          moneyAccountId: entry.moneyAccountId,
          moneyAccountName: accountName,
          referenceId: entry.referenceId,
          notes: entry.notes,
          createdAt: entry.createdAt,
        ),
      );
    }

    return result;
  }

  @override
  Future<Money> getTotalReceivables({String? merchantId, String? branchId}) async {
    var query = _db.select(_db.customers)..where((c) => c.isActive.equals(true) & c.currentBalance.isBiggerThanValue(0));
    if (merchantId != null) {
      query = query..where((c) => c.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((c) => c.branchId.equals(branchId));
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, c) => sum + c.currentBalance);
    return Money(totalUnits);
  }

  @override
  Future<Money> getTotalPayables({String? merchantId, String? branchId}) async {
    var query = _db.select(_db.suppliers)..where((s) => s.isActive.equals(true) & s.currentBalance.isBiggerThanValue(0));
    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, s) => sum + s.currentBalance);
    return Money(totalUnits);
  }

  @override
  Future<void> seedDefaultPartiesIfEmpty(String merchantId, String branchId) =>
      _db.transaction(() async {
        await BranchParties(_db).requireBranch(merchantId, branchId);
        final walkInCustomer = await (_db.select(_db.customers)
              ..where((c) => c.merchantId.equals(merchantId) &
                  c.branchId.equals(branchId) & c.isWalkIn.equals(true)))
            .getSingleOrNull();
        if (walkInCustomer == null) {
          await _db.into(_db.customers).insert(CustomersCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: Value(branchId),
            isWalkIn: const Value(true),
            name: 'عميل نقدي عام',
            phone: const Value(''),
            notes: const Value('العميل الافتراضي للمبيعات النقدية السريعة'),
          ));
        }

        final account = await (_db.select(_db.moneyAccounts)
              ..where((m) => m.merchantId.equals(merchantId) & m.branchId.equals(branchId))
              ..limit(1))
            .getSingleOrNull();
        if (account == null) {
          await saveMoneyAccount(MoneyAccount(
            id: _uuid.v4(), merchantId: merchantId, branchId: branchId,
            name: 'درج الكاشير الرئيسي', type: MoneyAccountType.cash, isDefault: true,
          ));
          await saveMoneyAccount(MoneyAccount(
            id: _uuid.v4(), merchantId: merchantId, branchId: branchId,
            name: 'محفظة إنستاباي / كاش', type: MoneyAccountType.wallet,
          ));
        }
      });

  // ==========================================
  // MAPPER HELPERS
  // ==========================================

  // ==========================================
  // INTERNAL MONEY TRANSFERS OPERATIONS
  // ==========================================

  @override
  Future<void> transferMoney({
    required String merchantId,
    required String branchId,
    required String fromAccountId,
    required String toAccountId,
    required Money amount,
    String? transactionId,
    String? referenceNumber,
    String? notes,
  }) async {
    if (!amount.isPositive || fromAccountId == toAccountId ||
        transactionId?.trim().isEmpty == true) {
      throw ArgumentError('التحويل يحتاج مبلغًا موجبًا وحسابين مختلفين');
    }
    final transferId = transactionId ?? _uuid.v4();
    await _db.transaction(() async {
      final existing = await (_db.select(_db.moneyTransfers)
            ..where((row) => row.id.equals(transferId))).getSingleOrNull();
      if (existing != null) {
        final legs = await (_db.select(_db.moneyAccountMovements)
              ..where((row) => row.transactionId.equals(transferId) &
                  row.merchantId.equals(merchantId) & row.branchId.equals(branchId) &
                  row.kind.equals('transfer')))
            .get();
        if (existing.merchantId == merchantId && existing.branchId == branchId &&
            existing.fromAccountId == fromAccountId && existing.toAccountId == toAccountId &&
            existing.amount == amount.minorUnits && existing.referenceNumber == referenceNumber &&
            existing.notes == notes && legs.length == 2 &&
            legs.every((leg) => leg.currency == amount.currency.code) &&
            legs.any((leg) => leg.accountId == fromAccountId && leg.signedAmount == -amount.minorUnits) &&
            legs.any((leg) => leg.accountId == toAccountId && leg.signedAmount == amount.minorUnits)) {
          return;
        }
        throw StateError('معرّف التحويل مستخدم لعملية مختلفة');
      }

      final now = DateTime.now();
      final ledger = MoneyAccountLedger(_db);
      await ledger.post(
        merchantId: merchantId, branchId: branchId, accountId: fromAccountId,
        transactionId: transferId, kind: 'transfer', signedAmount: -amount.minorUnits,
        currency: amount.currency.code, effectiveAt: now,
      );
      await ledger.post(
        merchantId: merchantId, branchId: branchId, accountId: toAccountId,
        transactionId: transferId, kind: 'transfer', signedAmount: amount.minorUnits,
        currency: amount.currency.code, effectiveAt: now,
      );

      // 3. Record transfer entry
      await _db.into(_db.moneyTransfers).insert(
            MoneyTransfersCompanion.insert(
              id: transferId,
              merchantId: merchantId,
              branchId: branchId,
              fromAccountId: fromAccountId,
              toAccountId: toAccountId,
              amount: amount.minorUnits,
              referenceNumber: Value(referenceNumber),
              notes: Value(notes),
              createdAt: Value(now),
            ),
          );

      // 4. Audit log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: const Value('system'),
              action: 'money_transferred',
              entityType: 'money_transfer',
              entityId: transferId,
              detailsJson: Value(
                '{"from":"$fromAccountId","to":"$toAccountId","amount":${amount.minorUnits}}',
              ),
            ),
          );
    });
  }

  @override
  Future<List<MoneyTransfer>> getMoneyTransfers({
    String? merchantId,
    String? branchId,
  }) async {
    final fromAcc = _db.alias(_db.moneyAccounts, 'from_acc');
    final toAcc = _db.alias(_db.moneyAccounts, 'to_acc');

    final query = _db.select(_db.moneyTransfers).join([
      leftOuterJoin(fromAcc, fromAcc.id.equalsExp(_db.moneyTransfers.fromAccountId)),
      leftOuterJoin(toAcc, toAcc.id.equalsExp(_db.moneyTransfers.toAccountId)),
    ]);

    if (merchantId != null) {
      query.where(_db.moneyTransfers.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query.where(_db.moneyTransfers.branchId.equals(branchId));
    }

    query.orderBy([OrderingTerm.desc(_db.moneyTransfers.createdAt)]);

    final rows = await query.get();

    return rows.map((row) {
      final transfer = row.readTable(_db.moneyTransfers);
      final fromAccount = row.readTableOrNull(fromAcc);
      final toAccount = row.readTableOrNull(toAcc);

      return MoneyTransfer(
        id: transfer.id,
        merchantId: transfer.merchantId,
        branchId: transfer.branchId,
        fromAccountId: transfer.fromAccountId,
        fromAccountName: fromAccount?.name,
        toAccountId: transfer.toAccountId,
        toAccountName: toAccount?.name,
        amount: Money(transfer.amount),
        referenceNumber: transfer.referenceNumber,
        notes: transfer.notes,
        createdAt: transfer.createdAt,
      );
    }).toList();
  }

  Customer _mapCustomerEntryToDomain(CustomerEntry entry) {
    return Customer(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      isWalkIn: entry.isWalkIn,
      name: entry.name,
      phone: entry.phone,
      address: entry.address,
      notes: entry.notes,
      creditLimit: entry.creditLimit != null ? Money(entry.creditLimit!) : null,
      openingBalance: Money(entry.openingBalance),
      currentBalance: Money(entry.currentBalance),
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  Supplier _mapSupplierEntryToDomain(SupplierEntry entry) {
    return Supplier(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      name: entry.name,
      phone: entry.phone,
      address: entry.address,
      contactPerson: entry.contactPerson,
      notes: entry.notes,
      openingBalance: Money(entry.openingBalance),
      currentBalance: Money(entry.currentBalance),
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  MoneyAccount _mapMoneyAccountEntryToDomain(MoneyAccountEntry entry) {
    return MoneyAccount(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      name: entry.name,
      type: MoneyAccountType.fromString(entry.type),
      openingBalance: Money(entry.openingBalance),
      currentBalance: Money(entry.currentBalance),
      isDefault: entry.isDefault,
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }
}
