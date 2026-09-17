import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/money_transfer.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';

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
    String? searchQuery,
    bool? onlyWithBalance,
  }) async {
    var query = _db.select(_db.customers);

    if (merchantId != null) {
      query = query..where((c) => c.merchantId.equals(merchantId));
    }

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
  Future<Customer?> getCustomerById(String id) async {
    final entry = await (_db.select(_db.customers)..where((c) => c.id.equals(id))).getSingleOrNull();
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
      final existing = await (_db.select(_db.customers)..where((c) => c.id.equals(customer.id))).getSingleOrNull();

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
                branchId: Value(branchId),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'update',
                payload: '{"id":"${customer.id}","name":"${customer.name}","phone":"${customer.phone ?? ""}"}',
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

        if (signedOpening != 0 && branchId != null) {
          final isDebit = signedOpening > 0;
          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: customer.merchantId,
                  branchId: branchId,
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
                branchId: Value(branchId ?? 'system'),
                userId: const Value('system'),
                action: 'customer_created',
                entityType: 'customer',
                entityId: customer.id,
                detailsJson: Value('{"name":"${customer.name}","balance":$signedOpening}'),
              ),
            );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(branchId),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'insert',
                payload: '{"id":"${customer.id}","name":"${customer.name}","phone":"${customer.phone ?? ""}"}',
                createdAt: customer.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteCustomer(String id) async {
    await (_db.update(_db.customers)..where((c) => c.id.equals(id))).write(
      CustomersCompanion(
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // ==========================================
  // SUPPLIER OPERATIONS
  // ==========================================

  @override
  Future<List<Supplier>> getSuppliers({
    String? merchantId,
    String? searchQuery,
    bool? onlyWithBalance,
  }) async {
    var query = _db.select(_db.suppliers);

    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }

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
  Future<Supplier?> getSupplierById(String id) async {
    final entry = await (_db.select(_db.suppliers)..where((s) => s.id.equals(id))).getSingleOrNull();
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
      final existing = await (_db.select(_db.suppliers)..where((s) => s.id.equals(supplier.id))).getSingleOrNull();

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
                branchId: Value(branchId),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'update',
                payload: '{"id":"${supplier.id}","name":"${supplier.name}","phone":"${supplier.phone ?? ""}"}',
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

        if (signedOpening != 0 && branchId != null) {
          final isDebit = signedOpening < 0;
          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: supplier.merchantId,
                  branchId: branchId,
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
                branchId: Value(branchId ?? 'system'),
                userId: const Value('system'),
                action: 'supplier_created',
                entityType: 'supplier',
                entityId: supplier.id,
                detailsJson: Value('{"name":"${supplier.name}","balance":$signedOpening}'),
              ),
            );

        await _db.into(_db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(branchId),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'insert',
                payload: '{"id":"${supplier.id}","name":"${supplier.name}","phone":"${supplier.phone ?? ""}"}',
                createdAt: supplier.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteSupplier(String id) async {
    await (_db.update(_db.suppliers)..where((s) => s.id.equals(id))).write(
      SuppliersCompanion(
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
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
  Future<void> saveMoneyAccount(MoneyAccount account) async {
    final existing = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).getSingleOrNull();

    if (existing != null) {
      await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).write(
        MoneyAccountsCompanion(
          name: Value(account.name),
          type: Value(account.type.toDbString()),
          openingBalance: Value(account.openingBalance.minorUnits),
          currentBalance: Value(account.currentBalance.minorUnits),
          isDefault: Value(account.isDefault),
          isActive: Value(account.isActive),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await _db.into(_db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: account.id,
              merchantId: account.merchantId,
              branchId: Value(account.branchId),
              name: account.name,
              type: account.type.toDbString(),
              openingBalance: Value(account.openingBalance.minorUnits),
              currentBalance: Value(account.currentBalance.minorUnits),
              isDefault: Value(account.isDefault),
              isActive: Value(account.isActive),
              createdAt: Value(account.createdAt),
              updatedAt: Value(account.updatedAt),
            ),
          );
    }
  }

  // ==========================================
  // STATEMENT OF ACCOUNT / LEDGER OPERATIONS
  // ==========================================

  @override
  Future<void> recordPartyTransaction(PartyTransaction transaction) async {
    await _db.transaction(() async {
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
            ),
          );

      final deltaUnits = transaction.amount.minorUnits;

      // 2. Update Party Balance
      if (transaction.partyType == PartyType.customer) {
        final customer = await (_db.select(_db.customers)..where((c) => c.id.equals(transaction.partyId))).getSingle();
        // For customer: debit (+) increases debt, credit (-) decreases debt (payment/collection)
        final newBalance = transaction.direction == TransactionDirection.debit
            ? customer.currentBalance + deltaUnits
            : customer.currentBalance - deltaUnits;

        await (_db.update(_db.customers)..where((c) => c.id.equals(transaction.partyId))).write(
          CustomersCompanion(
            currentBalance: Value(newBalance),
            updatedAt: Value(DateTime.now()),
          ),
        );
      } else {
        final supplier = await (_db.select(_db.suppliers)..where((s) => s.id.equals(transaction.partyId))).getSingle();
        // For supplier: credit (+) increases payable, debit (-) decreases payable (settlement/payment)
        final newBalance = transaction.direction == TransactionDirection.credit
            ? supplier.currentBalance + deltaUnits
            : supplier.currentBalance - deltaUnits;

        await (_db.update(_db.suppliers)..where((s) => s.id.equals(transaction.partyId))).write(
          SuppliersCompanion(
            currentBalance: Value(newBalance),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      // 3. Update Money Account Balance if targeted
      if (transaction.moneyAccountId != null) {
        final account = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(transaction.moneyAccountId!))).getSingle();

        // If customer collection (قبض): inflow to cash drawer (+)
        // If supplier payment (دفع): outflow from cash drawer (-)
        final int accountDelta;
        if (transaction.partyType == PartyType.customer && transaction.direction == TransactionDirection.credit) {
          accountDelta = deltaUnits; // Inflow
        } else if (transaction.partyType == PartyType.supplier && transaction.direction == TransactionDirection.debit) {
          accountDelta = -deltaUnits; // Outflow
        } else {
          accountDelta = 0;
        }

        if (accountDelta != 0) {
          await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).write(
            MoneyAccountsCompanion(
              currentBalance: Value(account.currentBalance + accountDelta),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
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

  @override
  Future<List<PartyTransaction>> getPartyTransactions(String partyId, PartyType partyType) async {
    final query = _db.select(_db.partyTransactions)
      ..where((t) => t.partyId.equals(partyId) & t.partyType.equals(partyType.toDbString()))
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);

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
  Future<Money> getTotalReceivables({String? merchantId}) async {
    var query = _db.select(_db.customers)..where((c) => c.isActive.equals(true) & c.currentBalance.isBiggerThanValue(0));
    if (merchantId != null) {
      query = query..where((c) => c.merchantId.equals(merchantId));
    }
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, c) => sum + c.currentBalance);
    return Money(totalUnits);
  }

  @override
  Future<Money> getTotalPayables({String? merchantId}) async {
    var query = _db.select(_db.suppliers)..where((s) => s.isActive.equals(true) & s.currentBalance.isBiggerThanValue(0));
    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, s) => sum + s.currentBalance);
    return Money(totalUnits);
  }

  @override
  Future<void> seedDefaultPartiesIfEmpty(String merchantId, String branchId) async {
    // 1. Check if general cash customer exists
    final customerCount = await (_db.select(_db.customers)..where((c) => c.merchantId.equals(merchantId))).get();
    if (customerCount.isEmpty) {
      await _db.into(_db.customers).insert(
            CustomersCompanion.insert(
              id: 'cust-general-cash',
              merchantId: merchantId,
              name: 'عميل نقدي عام',
              phone: const Value(''),
              notes: const Value('العميل الافتراضي للمبيعات النقدية السريعة'),
              openingBalance: const Value(0),
              currentBalance: const Value(0),
              isActive: const Value(true),
            ),
          );
    }

    // 2. Check if primary money accounts exist
    final accountCount = await (_db.select(_db.moneyAccounts)..where((m) => m.merchantId.equals(merchantId))).get();
    if (accountCount.isEmpty) {
      await _db.into(_db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: 'ma-cash-primary',
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'درج الكاشير الرئيسي',
              type: 'cash',
              openingBalance: const Value(0),
              currentBalance: const Value(0),
              isDefault: const Value(true),
              isActive: const Value(true),
            ),
          );

      await _db.into(_db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: 'ma-wallet-instapay',
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'محفظة إنستاباي / كاش',
              type: 'wallet',
              openingBalance: const Value(0),
              currentBalance: const Value(0),
              isDefault: const Value(false),
              isActive: const Value(true),
            ),
          );
    }
  }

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
    String? referenceNumber,
    String? notes,
  }) async {
    await _db.transaction(() async {
      // 1. Deduct from source account
      final fromAcc = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(fromAccountId))).getSingle();
      final newFromBalance = fromAcc.currentBalance - amount.minorUnits;
      await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(fromAccountId))).write(
        MoneyAccountsCompanion(
          currentBalance: Value(newFromBalance),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // 2. Add to destination account
      final toAcc = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(toAccountId))).getSingle();
      final newToBalance = toAcc.currentBalance + amount.minorUnits;
      await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(toAccountId))).write(
        MoneyAccountsCompanion(
          currentBalance: Value(newToBalance),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // 3. Record transfer entry
      final transferId = _uuid.v4();
      final now = DateTime.now();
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
