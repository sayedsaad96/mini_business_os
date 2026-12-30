import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/canonical_json.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/money_transfer.dart';
import '../../domain/models/payment_allocation.dart';
import '../../domain/models/payment_cheque.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import '../services/payment_allocator.dart';

class PartyRepositoryImpl implements PartyRepository {
  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;

  /// Carries money transfers through the protected posting path: session,
  /// branch membership, role matrix, device licence and restore lock.
  final PostingGateway? _postingGateway;
  static const _uuid = Uuid();

  PartyRepositoryImpl(this._db, {this._authorizer, this._postingGateway});

  Future<void> _postOpening(
    PostingGateway gateway, {
    required String merchantId,
    required String branchId,
    required String type,
    required String id,
    required String name,
    required String openingId,
    required int signedAmount,
    required DateTime createdAt,
    required Future<void> Function(String actorId) insertParty,
  }) async {
    final identity = {
      'party_type': type,
      'party_id': id,
      'name': name,
      'opening_balance': signedAmount,
    };
    await gateway.post(
      PostingRequest(
        merchantId: merchantId,
        branchId: branchId,
        action: partyTransactionAction,
        transactionId: 'opening:$type:$id',
        payloadHash: contentHash(identity),
      ),
      (context) async {
        await insertParty(context.actorId);
        final row = await (_db.select(
          _db.partyTransactions,
        )..where((r) => r.id.equals(openingId))).getSingle();
        return PostingCommit(
          effectiveAt: createdAt,
          effects: {...identity, 'party_transaction': row.toJson()},
        );
      },
    );
  }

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
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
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
    final currencies = await resolveMerchantCurrencies(
      _db,
      entries.map((entry) => entry.merchantId),
    );
    return entries
        .map(
          (entry) => _mapCustomerEntryToDomain(
            entry,
            currency: currencies[entry.merchantId] ?? Currency.egp,
          ),
        )
        .toList();
  }

  @override
  Future<Customer?> getCustomerById(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.customers)..where((c) => c.id.equals(id));
    if (merchantId != null) query.where((c) => c.merchantId.equals(merchantId));
    if (branchId != null) query.where((c) => c.branchId.equals(branchId));
    final entry = await query.getSingleOrNull();
    if (entry == null) return null;
    final currency = await resolveMerchantCurrency(_db, entry.merchantId);
    return _mapCustomerEntryToDomain(entry, currency: currency);
  }

  @override
  Future<void> saveCustomer(
    Customer customer, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: customer.merchantId,
      branchId: branchId ?? customer.branchId,
    );
    await _db.transaction(() async {
      final ownerBranch = _ownerBranch(branchId, customer.branchId);
      await BranchParties(_db).requireBranch(customer.merchantId, ownerBranch);
      final existing = await (_db.select(
        _db.customers,
      )..where((c) => c.id.equals(customer.id))).getSingleOrNull();
      if (customer.isWalkIn ||
          customer.id == 'cust-general-cash' ||
          existing?.isWalkIn == true ||
          (existing != null &&
              (existing.merchantId != customer.merchantId ||
                  existing.branchId != ownerBranch))) {
        throw StateError(
          l10n(
            'العميل غير متاح للتعديل في هذا الفرع',
            'Customer is not available for editing in this branch',
          ),
        );
      }

      if (existing != null) {
        await (_db.update(
          _db.customers,
        )..where((c) => c.id.equals(customer.id))).write(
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

        await _db
            .into(_db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'update',
                payload: jsonEncode({
                  'id': customer.id,
                  'branchId': ownerBranch,
                  'name': customer.name,
                  'phone': customer.phone ?? '',
                }),
                createdAt: DateTime.now(),
              ),
            );
      } else {
        var signedOpening = customer.openingBalance.minorUnits;
        if (initialBalance != null && initialBalance.isPositive) {
          final isCredit = initialDirection == TransactionDirection.credit;
          signedOpening = isCredit
              ? -initialBalance.minorUnits
              : initialBalance.minorUnits;
        }

        final openingId = _uuid.v4();
        Future<void> insertParty(String actorId) async {
          await _db
              .into(_db.customers)
              .insert(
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
            await _db
                .into(_db.partyTransactions)
                .insert(
                  PartyTransactionsCompanion.insert(
                    id: openingId,
                    merchantId: customer.merchantId,
                    branchId: ownerBranch,
                    partyType: 'customer',
                    partyId: customer.id,
                    transactionType: 'opening_balance',
                    amount: signedOpening.abs(),
                    direction: isDebit ? 'debit' : 'credit',
                    notes: Value(
                      l10n(
                        'رصيد افتتاحي أولي للعميل',
                        'Initial opening balance for customer',
                      ),
                    ),
                    createdAt: Value(customer.createdAt),
                  ),
                );
          }

          await _db
              .into(_db.auditLogs)
              .insert(
                AuditLogsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: customer.merchantId,
                  branchId: Value(ownerBranch),
                  userId: Value(actorId),
                  action: 'customer_created',
                  entityType: 'customer',
                  entityId: customer.id,
                  detailsJson: Value(
                    jsonEncode({
                      'name': customer.name,
                      'balance': signedOpening,
                    }),
                  ),
                ),
              );
        }

        final gateway = _postingGateway;
        if (signedOpening != 0 && gateway != null) {
          await _postOpening(
            gateway,
            merchantId: customer.merchantId,
            branchId: ownerBranch,
            type: 'customer',
            id: customer.id,
            name: customer.name,
            openingId: openingId,
            signedAmount: signedOpening,
            createdAt: customer.createdAt,
            insertParty: insertParty,
          );
          return;
        }
        await insertParty('system');
        await _db
            .into(_db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: customer.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'customer',
                entityId: customer.id,
                operation: 'insert',
                payload: jsonEncode({
                  'id': customer.id,
                  'branchId': ownerBranch,
                  'name': customer.name,
                  'phone': customer.phone ?? '',
                }),
                createdAt: customer.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteCustomer(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
      if (merchantId == null || branchId == null) {
        throw StateError(
          l10n(
            'حدّد فرع العميل قبل إيقافه',
            'Specify the customer branch before deactivating',
          ),
        );
      }
      final customer = await BranchParties(_db)
          .customer(merchantId, branchId, id);
      if (customer.isWalkIn) {
        throw StateError(
          l10n(
            'العميل النقدي العام لا يمكن إيقافه',
            'The default walk-in customer cannot be deactivated',
          ),
        );
      }
      await (_db.update(_db.customers)..where((c) => c.id.equals(id))).write(
        CustomersCompanion(
          isActive: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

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
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    var query = _db.select(_db.suppliers);

    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));

    query = query..where((s) => s.isActive.equals(true));

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = '%${searchQuery.trim().toLowerCase()}%';
      query = query
        ..where(
          (s) =>
              s.name.lower().like(q) |
              s.phone.like(q) |
              s.contactPerson.like(q),
        );
    }

    if (onlyWithBalance == true) {
      query = query..where((s) => s.currentBalance.equals(0).not());
    }

    query = query..orderBy([(s) => OrderingTerm.asc(s.name)]);

    final entries = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      entries.map((entry) => entry.merchantId),
    );
    return entries
        .map(
          (entry) => _mapSupplierEntryToDomain(
            entry,
            currency: currencies[entry.merchantId] ?? Currency.egp,
          ),
        )
        .toList();
  }

  @override
  Future<Supplier?> getSupplierById(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.suppliers)..where((s) => s.id.equals(id));
    if (merchantId != null) query.where((s) => s.merchantId.equals(merchantId));
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));
    final entry = await query.getSingleOrNull();
    if (entry == null) return null;
    final currency = await resolveMerchantCurrency(_db, entry.merchantId);
    return _mapSupplierEntryToDomain(entry, currency: currency);
  }

  @override
  Future<void> saveSupplier(
    Supplier supplier, {
    Money? initialBalance,
    TransactionDirection? initialDirection,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: supplier.merchantId,
      branchId: branchId ?? supplier.branchId,
    );
    await _db.transaction(() async {
      final ownerBranch = _ownerBranch(branchId, supplier.branchId);
      await BranchParties(_db).requireBranch(supplier.merchantId, ownerBranch);
      final existing = await (_db.select(
        _db.suppliers,
      )..where((s) => s.id.equals(supplier.id))).getSingleOrNull();
      if (existing != null &&
          (existing.merchantId != supplier.merchantId ||
              existing.branchId != ownerBranch)) {
        throw StateError(
          l10n(
            'المورد غير متاح للتعديل في هذا الفرع',
            'Supplier is not available for editing in this branch',
          ),
        );
      }

      if (existing != null) {
        await (_db.update(
          _db.suppliers,
        )..where((s) => s.id.equals(supplier.id))).write(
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

        await _db
            .into(_db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'update',
                payload: jsonEncode({
                  'id': supplier.id,
                  'branchId': ownerBranch,
                  'name': supplier.name,
                  'phone': supplier.phone ?? '',
                }),
                createdAt: DateTime.now(),
              ),
            );
      } else {
        var signedOpening = supplier.openingBalance.minorUnits;
        if (initialBalance != null && initialBalance.isPositive) {
          // For supplier, default credit is payable (we owe supplier). Debit is advance credit (supplier owes us).
          final isDebit = initialDirection == TransactionDirection.debit;
          signedOpening = isDebit
              ? -initialBalance.minorUnits
              : initialBalance.minorUnits;
        }

        final openingId = _uuid.v4();
        Future<void> insertParty(String actorId) async {
          await _db
              .into(_db.suppliers)
              .insert(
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
            await _db
                .into(_db.partyTransactions)
                .insert(
                  PartyTransactionsCompanion.insert(
                    id: openingId,
                    merchantId: supplier.merchantId,
                    branchId: ownerBranch,
                    partyType: 'supplier',
                    partyId: supplier.id,
                    transactionType: 'opening_balance',
                    amount: signedOpening.abs(),
                    direction: isDebit ? 'debit' : 'credit',
                    notes: Value(
                      l10n(
                        'رصيد افتتاحي أولي للمورد',
                        'Initial opening balance for supplier',
                      ),
                    ),
                    createdAt: Value(supplier.createdAt),
                  ),
                );
          }

          await _db
              .into(_db.auditLogs)
              .insert(
                AuditLogsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: supplier.merchantId,
                  branchId: Value(ownerBranch),
                  userId: Value(actorId),
                  action: 'supplier_created',
                  entityType: 'supplier',
                  entityId: supplier.id,
                  detailsJson: Value(
                    jsonEncode({
                      'name': supplier.name,
                      'balance': signedOpening,
                    }),
                  ),
                ),
              );
        }

        final gateway = _postingGateway;
        if (signedOpening != 0 && gateway != null) {
          await _postOpening(
            gateway,
            merchantId: supplier.merchantId,
            branchId: ownerBranch,
            type: 'supplier',
            id: supplier.id,
            name: supplier.name,
            openingId: openingId,
            signedAmount: signedOpening,
            createdAt: supplier.createdAt,
            insertParty: insertParty,
          );
          return;
        }
        await insertParty('system');
        await _db
            .into(_db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: _uuid.v4(),
                merchantId: supplier.merchantId,
                branchId: Value(ownerBranch),
                entityType: 'supplier',
                entityId: supplier.id,
                operation: 'insert',
                payload: jsonEncode({
                  'id': supplier.id,
                  'branchId': ownerBranch,
                  'name': supplier.name,
                  'phone': supplier.phone ?? '',
                }),
                createdAt: supplier.createdAt,
              ),
            );
      }
    });
  }

  @override
  Future<void> deleteSupplier(
    String id, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
      if (merchantId == null || branchId == null) {
        throw StateError(
          l10n(
            'حدّد فرع المورد قبل إيقافه',
            'Specify the supplier branch before deactivating',
          ),
        );
      }
      await BranchParties(_db).supplier(merchantId, branchId, id);
      await (_db.update(_db.suppliers)..where((s) => s.id.equals(id))).write(
        SuppliersCompanion(
          isActive: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  String _ownerBranch(String? requested, String? storedInProfile) {
    final branch = requested ?? storedInProfile;
    if (branch == null ||
        (storedInProfile != null && storedInProfile != branch)) {
      throw StateError(
        l10n(
          'حدّد فرعًا واحدًا صحيحًا للطرف',
          'Specify a single valid branch for the party',
        ),
      );
    }
    return branch;
  }

  // ==========================================
  // MONEY ACCOUNTS OPERATIONS
  // ==========================================

  @override
  Future<List<MoneyAccount>> getMoneyAccounts({
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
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
    final currencies = await resolveMerchantCurrencies(
      _db,
      entries.map((entry) => entry.merchantId),
    );
    return entries
        .map(
          (entry) => _mapMoneyAccountEntryToDomain(
            entry,
            currency: currencies[entry.merchantId] ?? Currency.egp,
          ),
        )
        .toList();
  }

  @override
  Future<MoneyAccount?> getMoneyAccountById(String id) async {
    final session = await _authorizer?.requireCapability(
      AppCapability.viewParties,
    );
    final entry = await (_db.select(
      _db.moneyAccounts,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
    if (entry != null &&
        session != null &&
        (entry.merchantId != session.merchantId ||
            (entry.branchId != null && entry.branchId != session.branchId))) {
      throw StateError(StaffAccessAuthorizer.accessDeniedMessage);
    }
    if (entry == null) return null;
    final currency = await resolveMerchantCurrency(_db, entry.merchantId);
    return _mapMoneyAccountEntryToDomain(entry, currency: currency);
  }

  @override
  Future<void> saveMoneyAccount(MoneyAccount account) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: account.merchantId,
      branchId: account.branchId,
    );
    final gateway = _postingGateway;
    final existing = await (_db.select(
      _db.moneyAccounts,
    )..where((row) => row.id.equals(account.id))).getSingleOrNull();
    // Only a funded new account moves money and becomes a posting; metadata
    // edits and unfunded accounts stay plain writes.
    if (gateway == null ||
        existing != null ||
        account.openingBalance.minorUnits == 0) {
      await _saveMoneyAccountInternal(account);
      return;
    }
    await gateway.post(
      PostingRequest(
        transactionId: account.id,
        action: moneyAccountOpenAction,
        payloadHash: contentHash([
          account.id,
          account.openingBalance.minorUnits,
          account.openingBalance.currency.code,
        ]),
        merchantId: account.merchantId,
        branchId: account.branchId,
      ),
      (_) async {
        await _saveMoneyAccountInternal(account);
        final movement =
            await (_db.select(_db.moneyAccountMovements)..where(
                  (row) =>
                      row.accountId.equals(account.id) &
                      row.kind.equals('opening'),
                ))
                .getSingle();
        return PostingCommit(
          effectiveAt: account.createdAt,
          effects: {
            'money_account_opening': {
              'account_id': account.id,
              'merchant_id': account.merchantId,
              'branch_id': account.branchId,
              'opening_balance': account.openingBalance.minorUnits,
              'currency': account.openingBalance.currency.code,
            },
            'money_account_movements': [movement.toJson()],
          },
        );
      },
    );
  }

  Future<void> _saveMoneyAccountInternal(MoneyAccount account) =>
      _db.transaction(() async {
        final trimmedName = account.name.trim();
        if (trimmedName.isEmpty) {
          throw ArgumentError(
            l10n('اسم الحساب المالي مطلوب', 'Account name is required'),
          );
        }
        final existing = await (_db.select(
          _db.moneyAccounts,
        )..where((m) => m.id.equals(account.id))).getSingleOrNull();

        if (existing != null) {
          if (existing.merchantId != account.merchantId ||
              existing.branchId != account.branchId ||
              existing.openingBalance != account.openingBalance.minorUnits) {
            throw StateError(
              l10n(
                'ملكية الحساب ورصيده الافتتاحي ثابتان بعد الإنشاء',
                'Account ownership and opening balance cannot be changed after creation',
              ),
            );
          }
          if (account.isDefault && account.branchId != null) {
            await (_db.update(_db.moneyAccounts)..where(
                  (m) =>
                      m.merchantId.equals(account.merchantId) &
                      m.branchId.equals(account.branchId!) &
                      m.id.isNotValue(account.id),
                ))
                .write(const MoneyAccountsCompanion(isDefault: Value(false)));
          }
          await (_db.update(
            _db.moneyAccounts,
          )..where((m) => m.id.equals(account.id))).write(
            MoneyAccountsCompanion(
              name: Value(trimmedName),
              type: Value(account.type.toDbString()),
              isDefault: Value(account.isDefault),
              isActive: Value(account.isActive),
              updatedAt: Value(DateTime.now()),
            ),
          );
        } else {
          final branchId = account.branchId;
          if (branchId == null ||
              account.openingBalance != account.currentBalance) {
            throw ArgumentError(
              l10n(
                'الحساب الجديد يحتاج فرعًا ورصيدًا افتتاحيًا واضحًا',
                'A new account requires a branch and a clear opening balance',
              ),
            );
          }
          if (account.isDefault) {
            await (_db.update(_db.moneyAccounts)..where(
                  (m) =>
                      m.merchantId.equals(account.merchantId) &
                      m.branchId.equals(branchId) &
                      m.id.isNotValue(account.id),
                ))
                .write(const MoneyAccountsCompanion(isDefault: Value(false)));
          }
          await _db
              .into(_db.moneyAccounts)
              .insert(
                MoneyAccountsCompanion.insert(
                  id: account.id,
                  merchantId: account.merchantId,
                  branchId: Value(account.branchId),
                  name: trimmedName,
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
            merchantId: account.merchantId,
            branchId: branchId,
            accountId: account.id,
            transactionId: account.id,
            kind: 'opening',
            signedAmount: account.openingBalance.minorUnits,
            currency: account.openingBalance.currency.code,
            effectiveAt: account.createdAt,
          );
        }
      });

  // ==========================================
  // STATEMENT OF ACCOUNT / LEDGER OPERATIONS
  // ==========================================

  @override
  Future<void> recordPartyTransaction(
    PartyTransaction transaction, {
    List<PaymentAllocationRequest>? allocations,
  }) async {
    await _authorizer?.requireCapability(
      _capabilityForVoucher(transaction),
      merchantId: transaction.merchantId,
      branchId: transaction.branchId,
    );
    final gateway = _postingGateway;
    if (gateway == null) {
      // Unwired (unit tests without a posting session): pre-gateway behaviour.
      await _recordPartyTransaction(transaction, allocations: allocations);
      return;
    }
    // The voucher reference plus its full content is the posting identity:
    // a retry after a lost response replays the receipt, and a different
    // voucher under the same reference is refused before anything is written.
    await gateway.post(
      PostingRequest(
        transactionId: transaction.id,
        action: _isCustomerReceipt(transaction)
            ? customerReceiptAction
            : _isSupplierPayment(transaction)
            ? supplierPaymentAction
            : partyTransactionAction,
        payloadHash: _paymentRequestHash(transaction, allocations),
        merchantId: transaction.merchantId,
        branchId: transaction.branchId,
      ),
      (context) => _recordPartyTransaction(
        transaction,
        allocations: allocations,
        context: context,
      ),
    );
  }

  AppCapability _capabilityForVoucher(PartyTransaction transaction) {
    if (_isCustomerReceipt(transaction)) return AppCapability.recordReceipt;
    if (_isSupplierPayment(transaction)) {
      return AppCapability.recordDisbursement;
    }
    return AppCapability.manageParties;
  }

  bool _isCustomerReceipt(PartyTransaction transaction) =>
      transaction.partyType == PartyType.customer &&
      transaction.transactionType == PartyTransactionType.paymentCollection &&
      transaction.direction == TransactionDirection.credit;

  bool _isSupplierPayment(PartyTransaction transaction) =>
      transaction.partyType == PartyType.supplier &&
      transaction.transactionType == PartyTransactionType.paymentSettlement &&
      transaction.direction == TransactionDirection.debit;

  /// The staff member behind a posting, or null outside a posting session.
  String? _actor(PostingContext? context) =>
      context != null && context.actorId.isNotEmpty ? context.actorId : null;

  Future<PostingCommit> _recordPartyTransaction(
    PartyTransaction transaction, {
    List<PaymentAllocationRequest>? allocations,
    bool clearingCheque = false,
    PostingContext? context,
  }) async {
    if (!transaction.amount.isPositive) {
      throw ArgumentError(
        l10n(
          'مبلغ السند يجب أن يكون موجبًا',
          'Voucher amount must be positive',
        ),
      );
    }
    final type = transaction.transactionType;
    if (type == PartyTransactionType.chequeReversal) {
      throw ArgumentError(
        l10n(
          'عكس الشيك يتم من سجل الشيكات',
          'Cheque reversal must be done from the cheques log',
        ),
      );
    }
    final voucher =
        type == PartyTransactionType.paymentCollection ||
        type == PartyTransactionType.paymentSettlement;
    final receipt = _isCustomerReceipt(transaction);
    final payment = _isSupplierPayment(transaction);
    if ((voucher ||
            transaction.moneyAccountId != null ||
            allocations != null) &&
        !receipt &&
        !payment) {
      throw ArgumentError(
        l10n(
          'اتجاه السند ونوعه لا يناسبان حركة الدفع',
          'Voucher direction and type do not match this payment movement',
        ),
      );
    }
    final requested = allocations == null
        ? null
        : List<PaymentAllocationRequest>.of(allocations, growable: false);
    final requestHash = voucher
        ? _paymentRequestHash(transaction, requested)
        : null;
    await _db.transaction(() async {
      final allocator = PaymentAllocator(_db);
      if (!clearingCheque && await _findCheque(transaction.id) != null) {
        throw StateError(
          l10n(
            'مرجع السند محجوز لشيك مسجّل',
            'Voucher reference is reserved for a registered cheque',
          ),
        );
      }
      if (requestHash != null) {
        if (transaction.id.trim().isEmpty ||
            transaction.amount.currency !=
                await allocator.currencyFor(transaction.merchantId)) {
          throw StateError(
            l10n(
              'مرجع السند أو عملته غير صالحين للنشاط',
              'Voucher reference or currency is invalid for this business',
            ),
          );
        }
        final existing = await (_db.select(
          _db.partyTransactions,
        )..where((row) => row.id.equals(transaction.id))).getSingleOrNull();
        if (existing != null) {
          if (existing.paymentRequestHash == requestHash) return;
          throw StateError(
            l10n(
              'مرجع السند سبق استخدامه لعملية مختلفة',
              'Voucher reference was already used for a different operation',
            ),
          );
        }
      }
      await _insertPartyTransaction(transaction, requestHash: requestHash);
      await _applyPartyBalance(transaction);
      final deltaUnits = transaction.amount.minorUnits;

      // 3. Update Money Account Balance if targeted
      if (transaction.moneyAccountId != null) {
        await MoneyAccountLedger(_db).post(
          merchantId: transaction.merchantId,
          branchId: transaction.branchId,
          accountId: transaction.moneyAccountId!,
          transactionId: transaction.id,
          kind: clearingCheque
              ? MoneyAccountLedger.chequeClearance
              : receipt
              ? 'customer_receipt'
              : 'supplier_payment',
          signedAmount: receipt ? deltaUnits : -deltaUnits,
          currency: transaction.amount.currency.code,
          effectiveAt: transaction.createdAt,
          actorId: _actor(context),
          deviceId: context?.deviceId,
          sessionId: context?.sessionId,
        );
      }
      if (voucher) {
        await allocator.allocate(
          (
            merchantId: transaction.merchantId,
            branchId: transaction.branchId,
            partyType: transaction.partyType,
            partyId: transaction.partyId,
          ),
          transaction,
          requested,
        );
      }

      // 4. Audit Log
      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: transaction.merchantId,
              branchId: Value(transaction.branchId),
              userId: Value(_actor(context) ?? 'system'),
              action: 'party_transaction_recorded',
              entityType: transaction.partyType.toDbString(),
              entityId: transaction.partyId,
              detailsJson: Value(
                '{"type":"${transaction.transactionType.toDbString()}","amount":${transaction.amount.minorUnits},"direction":"${transaction.direction.toDbString()}"}',
              ),
            ),
          );
    });
    return PostingCommit(
      effectiveAt: transaction.createdAt,
      effects: await _partyLedgerEffects(transaction.id),
    );
  }

  /// The ledger rows one party entry produced: the entry, its account
  /// movements and the invoice allocations it settled.
  Future<Map<String, Object?>> _partyLedgerEffects(String transactionId) async {
    final entry = await (_db.select(
      _db.partyTransactions,
    )..where((row) => row.id.equals(transactionId))).getSingle();
    final movements = await (_db.select(
      _db.moneyAccountMovements,
    )..where((row) => row.transactionId.equals(transactionId))).get();
    final allocations = await (_db.select(
      _db.paymentAllocations,
    )..where((row) => row.paymentId.equals(transactionId))).get();
    return {
      'party_transaction': entry.toJson(),
      'money_account_movements': [for (final row in movements) row.toJson()],
      'payment_allocations': [for (final row in allocations) row.toJson()],
    };
  }

  Future<int> _insertPartyTransaction(
    PartyTransaction transaction, {
    String? requestHash,
  }) => _db
      .into(_db.partyTransactions)
      .insert(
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

  Future<void> _applyPartyBalance(
    PartyTransaction transaction, {
    bool activeOnly = true,
  }) async {
    final parties = BranchParties(_db);
    final customerTransaction = transaction.partyType == PartyType.customer;
    final increasesDebt =
        transaction.direction ==
        (customerTransaction
            ? TransactionDirection.debit
            : TransactionDirection.credit);
    final amount = BigInt.from(transaction.amount.minorUnits);
    final delta = increasesDebt ? amount : -amount;
    int balanceAfter(int current) =>
        MoneyAccountLedger.checkedMinorUnits(BigInt.from(current) + delta);
    final now = DateTime.now();
    if (customerTransaction) {
      final customer = await parties.customer(
        transaction.merchantId,
        transaction.branchId,
        transaction.partyId,
        activeOnly: activeOnly,
      );
      if (customer.isWalkIn) {
        throw StateError(
          l10n(
            'العميل النقدي العام لا يقبل حركة على حسابه',
            'The walk-in cash customer cannot have ledger transactions',
          ),
        );
      }
      await (_db.update(
        _db.customers,
      )..where((row) => row.id.equals(customer.id))).write(
        CustomersCompanion(
          currentBalance: Value(balanceAfter(customer.currentBalance)),
          updatedAt: Value(now),
        ),
      );
    } else {
      final supplier = await parties.supplier(
        transaction.merchantId,
        transaction.branchId,
        transaction.partyId,
        activeOnly: activeOnly,
      );
      await (_db.update(
        _db.suppliers,
      )..where((row) => row.id.equals(supplier.id))).write(
        SuppliersCompanion(
          currentBalance: Value(balanceAfter(supplier.currentBalance)),
          updatedAt: Value(now),
        ),
      );
    }
  }

  String _paymentRequestHash(
    PartyTransaction voucher,
    List<PaymentAllocationRequest>? allocations,
  ) {
    final selections =
        allocations
            ?.map(
              (entry) => jsonEncode([
                entry.invoiceId,
                entry.installmentId,
                entry.amount.minorUnits,
                entry.amount.currency.code,
                entry.amount.currency.decimalDigits,
              ]),
            )
            .toList()
          ?..sort();
    final request = jsonEncode([
      voucher.id,
      voucher.merchantId,
      voucher.branchId,
      voucher.partyType.name,
      voucher.partyId,
      voucher.transactionType.name,
      voucher.direction.name,
      voucher.amount.minorUnits,
      voucher.amount.currency.code,
      voucher.moneyAccountId,
      voucher.referenceId,
      voucher.notes,
      voucher.createdAt.toUtc().microsecondsSinceEpoch,
      selections,
    ]);
    return sha256.convert(utf8.encode(request)).toString();
  }

  @override
  Future<void> registerCheque(PartyTransaction voucher) async {
    await _authorizer?.requireCapability(
      _capabilityForVoucher(voucher),
      merchantId: voucher.merchantId,
      branchId: voucher.branchId,
    );
    final gateway = _postingGateway;
    if (gateway == null) {
      // Unwired (unit tests without a posting session): pre-gateway behaviour.
      await _registerCheque(voucher);
      return;
    }
    await gateway.post(
      PostingRequest(
        transactionId: '${voucher.id}:register',
        action: chequePostingAction(
          'register',
          customer: _isCustomerReceipt(voucher),
        ),
        payloadHash: _paymentRequestHash(voucher, null),
        merchantId: voucher.merchantId,
        branchId: voucher.branchId,
      ),
      (_) async {
        await _registerCheque(voucher);
        return PostingCommit(
          effectiveAt: voucher.createdAt,
          effects: {
            'payment_cheque': (await _findCheque(voucher.id))!.toJson(),
          },
        );
      },
    );
  }

  /// Runs [work] as one cheque posting. Each lifecycle step keeps its own
  /// posting identity, so a retry after a lost response replays that step's
  /// receipt and never clears or reverses a cheque twice.
  Future<void> _postCheque(
    String verb, {
    required String merchantId,
    required String branchId,
    required String chequeId,
    required Future<PostingCommit> Function(
      PaymentChequeEntry cheque,
      PostingContext? context,
    )
    work,
  }) async {
    final gateway = _postingGateway;
    if (gateway == null) {
      // The read and the step share one transaction so concurrent steps on
      // the same cheque are serialized, exactly as before the gateway.
      await _db.transaction(() async {
        final cheque = await _requireCheque(merchantId, branchId, chequeId);
        await work(cheque, null);
      });
      return;
    }
    final cheque = await (_db.select(
      _db.paymentCheques,
    )..where((row) => row.id.equals(chequeId))).getSingleOrNull();
    if (cheque == null) {
      // Reports the unavailable cheque with the regular message.
      await _requireCheque(merchantId, branchId, chequeId);
      return;
    }
    await gateway.post(
      PostingRequest(
        transactionId: '$chequeId:$verb',
        action: chequePostingAction(
          verb,
          customer: cheque.partyType == 'customer',
        ),
        // Immutable cheque facts only: the step must hash the same before
        // and after it changed the cheque status.
        payloadHash: contentHash([
          cheque.id,
          verb,
          cheque.amount,
          cheque.currency,
        ]),
        merchantId: merchantId,
        branchId: branchId,
      ),
      (context) async {
        final locked = await _requireCheque(merchantId, branchId, chequeId);
        return work(locked, context);
      },
    );
  }

  Future<void> _registerCheque(PartyTransaction voucher) =>
      _db.transaction(() async {
        final number = voucher.referenceId?.trim();
        final account = voucher.moneyAccountId;
        final receipt = _isCustomerReceipt(voucher);
        if (voucher.id.trim().isEmpty ||
            number == null ||
            number.isEmpty ||
            account == null ||
            !voucher.amount.isPositive ||
            (!receipt && !_isSupplierPayment(voucher))) {
          throw ArgumentError(
            l10n(
              'الشيك يحتاج رقمًا وحسابًا بنكيًا وسندًا بمبلغ موجب',
              'A cheque requires a number, bank account, and a positive voucher amount',
            ),
          );
        }
        final parties = BranchParties(_db);
        await parties.requireBranch(voucher.merchantId, voucher.branchId);
        final requestHash = _paymentRequestHash(voucher, null);
        final existing = await _findCheque(voucher.id);
        if (existing != null) {
          if (existing.requestHash == requestHash &&
              existing.merchantId == voucher.merchantId &&
              existing.branchId == voucher.branchId) {
            return;
          }
          throw StateError(
            l10n(
              'مرجع الشيك سبق استخدامه لبيانات مختلفة',
              'Cheque reference was already used with different details',
            ),
          );
        }
        final previousVoucher = await (_db.select(
          _db.partyTransactions,
        )..where((entry) => entry.id.equals(voucher.id))).getSingleOrNull();
        if (previousVoucher != null) {
          throw StateError(
            l10n(
              'مرجع الشيك سبق استخدامه لسند مرحّل',
              'Cheque reference was already used for a posted voucher',
            ),
          );
        }
        if (voucher.amount.currency !=
            await getPaymentCurrency(voucher.merchantId)) {
          throw StateError(
            l10n(
              'عملة الشيك لا تطابق عملة النشاط',
              'Cheque currency does not match business currency',
            ),
          );
        }
        if (receipt) {
          final customer = await parties.customer(
            voucher.merchantId,
            voucher.branchId,
            voucher.partyId,
          );
          if (customer.isWalkIn) {
            throw StateError(
              l10n(
                'الشيك يحتاج عميلًا مسجّلًا',
                'A cheque requires a registered customer',
              ),
            );
          }
        } else {
          await parties.supplier(
            voucher.merchantId,
            voucher.branchId,
            voucher.partyId,
          );
        }
        await _requireChequeBank(voucher.merchantId, voucher.branchId, account);
        await _db
            .into(_db.paymentCheques)
            .insert(
              PaymentChequesCompanion.insert(
                id: voucher.id,
                merchantId: voucher.merchantId,
                branchId: voucher.branchId,
                partyType: voucher.partyType.toDbString(),
                partyId: voucher.partyId,
                accountId: account,
                currency: voucher.amount.currency.code,
                amount: voucher.amount.minorUnits,
                chequeNumber: number,
                notes: Value(voucher.notes),
                requestHash: requestHash,
                status: PaymentChequeStatus.pending.name,
                registeredAt: voucher.createdAt,
              ),
            );
        await _auditCheque(
          voucher.merchantId,
          voucher.branchId,
          voucher.id,
          PaymentChequeStatus.pending,
        );
      });

  @override
  Future<List<PaymentCheque>> getCheques({
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return _db.transaction(() async {
      await BranchParties(_db).requireBranch(merchantId, branchId);
      final cheques = _db.paymentCheques;
      final customers = _db.customers;
      final suppliers = _db.suppliers;
      final accounts = _db.moneyAccounts;
      final rows =
          await (_db.select(cheques).join([
                  leftOuterJoin(
                    customers,
                    cheques.partyType.equals('customer') &
                        customers.id.equalsExp(cheques.partyId) &
                        customers.merchantId.equals(merchantId) &
                        customers.branchId.equals(branchId),
                  ),
                  leftOuterJoin(
                    suppliers,
                    cheques.partyType.equals('supplier') &
                        suppliers.id.equalsExp(cheques.partyId) &
                        suppliers.merchantId.equals(merchantId) &
                        suppliers.branchId.equals(branchId),
                  ),
                  leftOuterJoin(
                    accounts,
                    accounts.id.equalsExp(cheques.accountId) &
                        accounts.merchantId.equals(merchantId) &
                        accounts.branchId.equals(branchId),
                  ),
                ])
                ..where(
                  cheques.merchantId.equals(merchantId) &
                      cheques.branchId.equals(branchId),
                )
                ..orderBy([
                  OrderingTerm.desc(cheques.registeredAt),
                  OrderingTerm.desc(cheques.id),
                ]))
              .get();
      if (rows.isEmpty) return [];
      final currency = await getPaymentCurrency(merchantId);
      return rows.map((row) {
        final cheque = row.readTable(cheques);
        return PaymentCheque(
          id: cheque.id,
          merchantId: cheque.merchantId,
          branchId: cheque.branchId,
          partyType: PartyType.fromString(cheque.partyType),
          partyId: cheque.partyId,
          partyName:
              row.readTableOrNull(customers)?.name ??
              row.readTableOrNull(suppliers)?.name ??
              l10n('طرف غير متاح', 'Unavailable party'),
          accountId: cheque.accountId,
          accountName:
              row.readTableOrNull(accounts)?.name ??
              l10n('حساب غير متاح', 'Unavailable account'),
          amount: Money(cheque.amount, currency: currency),
          chequeNumber: cheque.chequeNumber,
          notes: cheque.notes,
          status: PaymentChequeStatus.values.byName(cheque.status),
          registeredAt: cheque.registeredAt,
          clearedAt: cheque.clearedAt,
          reversedAt: cheque.reversedAt,
          cancelledAt: cheque.cancelledAt,
        );
      }).toList();
    });
  }

  @override
  Future<void> clearCheque({
    required String merchantId,
    required String branchId,
    required String chequeId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _postCheque(
      'clearance',
      merchantId: merchantId,
      branchId: branchId,
      chequeId: chequeId,
      work: (cheque, context) async {
        if (cheque.status == PaymentChequeStatus.cleared.name) {
          return PostingCommit(
            effectiveAt: cheque.clearedAt ?? DateTime.now(),
            effects: await _chequeEffects(cheque.id, cheque.clearingPaymentId),
          );
        }
        if (cheque.status != PaymentChequeStatus.pending.name) {
          throw StateError(
            l10n(
              'الشيك غير متاح للتصفية',
              'Cheque is not available for clearance',
            ),
          );
        }
        await _requireChequeBank(merchantId, branchId, cheque.accountId);
        final now = DateTime.now();
        final voucher = await _chequeTransaction(cheque, now);
        final settled = await _recordPartyTransaction(
          voucher,
          clearingCheque: true,
          context: context,
        );
        await _updateCheque(
          cheque,
          PaymentChequeStatus.cleared,
          PaymentChequesCompanion(
            status: Value(PaymentChequeStatus.cleared.name),
            clearedAt: Value(now),
            clearingPaymentId: Value(voucher.id),
          ),
        );
        return PostingCommit(
          effectiveAt: now,
          effects: {
            ...settled.effects,
            'payment_cheque': (await _findCheque(cheque.id))!.toJson(),
          },
        );
      },
    );
  }

  /// The cheque row together with the party ledger entry a step produced.
  Future<Map<String, Object?>> _chequeEffects(
    String chequeId,
    String? paymentId,
  ) async => {
    'payment_cheque': (await _findCheque(chequeId))!.toJson(),
    if (paymentId != null) ...await _partyLedgerEffects(paymentId),
  };

  @override
  Future<void> reverseCheque({
    required String merchantId,
    required String branchId,
    required String chequeId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _postCheque(
      'reversal',
      merchantId: merchantId,
      branchId: branchId,
      chequeId: chequeId,
      work: (cheque, context) async {
        if (cheque.status == PaymentChequeStatus.reversed.name) {
          return PostingCommit(
            effectiveAt: cheque.reversedAt ?? DateTime.now(),
            effects: await _chequeEffects(cheque.id, cheque.reversalPaymentId),
          );
        }
        final clearingPaymentId = cheque.clearingPaymentId;
        if (cheque.status != PaymentChequeStatus.cleared.name ||
            clearingPaymentId == null) {
          throw StateError(
            l10n(
              'يمكن عكس الشيك بعد تصفيته',
              'A cheque can only be reversed after clearance',
            ),
          );
        }
        final now = DateTime.now();
        final reversal = await _chequeTransaction(cheque, now, reverse: true);
        await _insertPartyTransaction(reversal);
        await _applyPartyBalance(reversal, activeOnly: false);
        await MoneyAccountLedger(_db).post(
          merchantId: merchantId,
          branchId: branchId,
          accountId: cheque.accountId,
          transactionId: reversal.id,
          kind: MoneyAccountLedger.chequeReversal,
          signedAmount: reversal.partyType == PartyType.customer
              ? -cheque.amount
              : cheque.amount,
          currency: cheque.currency,
          effectiveAt: now,
          reversesChequePaymentId: clearingPaymentId,
          actorId: _actor(context),
          deviceId: context?.deviceId,
          sessionId: context?.sessionId,
        );
        await PaymentAllocator(_db).reversePayment(
          (
            merchantId: merchantId,
            branchId: branchId,
            partyType: reversal.partyType,
            partyId: reversal.partyId,
          ),
          clearingPaymentId,
          reversal,
        );
        await _updateCheque(
          cheque,
          PaymentChequeStatus.reversed,
          PaymentChequesCompanion(
            status: Value(PaymentChequeStatus.reversed.name),
            reversedAt: Value(now),
            reversalPaymentId: Value(reversal.id),
          ),
        );
        return PostingCommit(
          effectiveAt: now,
          effects: await _chequeEffects(cheque.id, reversal.id),
        );
      },
    );
  }

  @override
  Future<void> cancelCheque({
    required String merchantId,
    required String branchId,
    required String chequeId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    await _postCheque(
      'cancel',
      merchantId: merchantId,
      branchId: branchId,
      chequeId: chequeId,
      work: (cheque, _) async {
        if (cheque.status != PaymentChequeStatus.cancelled.name) {
          if (cheque.status != PaymentChequeStatus.pending.name) {
            throw StateError(
              l10n(
                'يمكن إلغاء الشيك أثناء التعليق فقط',
                'A cheque can only be cancelled while pending',
              ),
            );
          }
          await _updateCheque(
            cheque,
            PaymentChequeStatus.cancelled,
            PaymentChequesCompanion(
              status: Value(PaymentChequeStatus.cancelled.name),
              cancelledAt: Value(DateTime.now()),
            ),
          );
        }
        return PostingCommit(
          effectiveAt: cheque.cancelledAt ?? DateTime.now(),
          effects: {'payment_cheque': (await _findCheque(cheque.id))!.toJson()},
        );
      },
    );
  }

  Future<PaymentChequeEntry?> _findCheque(String chequeId) => (_db.select(
    _db.paymentCheques,
  )..where((row) => row.id.equals(chequeId))).getSingleOrNull();

  Future<PaymentChequeEntry> _requireCheque(
    String merchantId,
    String branchId,
    String chequeId,
  ) async {
    await BranchParties(_db).requireBranch(merchantId, branchId);
    final cheque = await _findCheque(chequeId);
    if (cheque == null ||
        cheque.merchantId != merchantId ||
        cheque.branchId != branchId) {
      throw StateError(
        l10n(
          'الشيك غير متاح لهذا الفرع',
          'Cheque is not available for this branch',
        ),
      );
    }
    await _authorizer?.requireCapability(
      cheque.partyType == 'customer'
          ? AppCapability.recordReceipt
          : AppCapability.recordDisbursement,
      merchantId: merchantId,
      branchId: branchId,
    );
    return cheque;
  }

  Future<void> _requireChequeBank(
    String merchantId,
    String branchId,
    String accountId,
  ) async {
    final bank =
        await (_db.select(_db.moneyAccounts)..where(
              (account) =>
                  account.id.equals(accountId) &
                  account.merchantId.equals(merchantId) &
                  account.branchId.equals(branchId) &
                  account.isActive.equals(true) &
                  account.type.equals('bank'),
            ))
            .getSingleOrNull();
    if (bank == null) {
      throw StateError(
        l10n(
          'الشيك يحتاج حسابًا بنكيًا نشطًا من هذا الفرع',
          'A cheque requires an active bank account in this branch',
        ),
      );
    }
  }

  Future<PartyTransaction> _chequeTransaction(
    PaymentChequeEntry cheque,
    DateTime date, {
    bool reverse = false,
  }) async {
    final currency = await getPaymentCurrency(cheque.merchantId);
    if (currency.code != cheque.currency) {
      throw StateError(
        l10n(
          'عملة الشيك لا تطابق عملة النشاط',
          'Cheque currency does not match business currency',
        ),
      );
    }
    final partyType = PartyType.fromString(cheque.partyType);
    final receipt = partyType == PartyType.customer;
    return PartyTransaction(
      id: reverse ? PaymentAllocator.newChequeReversalId() : cheque.id,
      merchantId: cheque.merchantId,
      branchId: cheque.branchId,
      partyId: cheque.partyId,
      partyType: partyType,
      transactionType: reverse
          ? PartyTransactionType.chequeReversal
          : receipt
          ? PartyTransactionType.paymentCollection
          : PartyTransactionType.paymentSettlement,
      direction: receipt != reverse
          ? TransactionDirection.credit
          : TransactionDirection.debit,
      amount: Money(cheque.amount, currency: currency),
      moneyAccountId: cheque.accountId,
      referenceId: reverse ? cheque.id : cheque.chequeNumber,
      notes: reverse
          ? l10n(
              'عكس تصفية الشيك ${cheque.chequeNumber}',
              'Reversal of cheque #${cheque.chequeNumber} clearance',
            )
          : cheque.notes,
      createdAt: date,
    );
  }

  Future<void> _updateCheque(
    PaymentChequeEntry cheque,
    PaymentChequeStatus status,
    PaymentChequesCompanion values,
  ) async {
    final updated =
        await (_db.update(_db.paymentCheques)..where(
              (row) =>
                  row.id.equals(cheque.id) &
                  row.merchantId.equals(cheque.merchantId) &
                  row.branchId.equals(cheque.branchId) &
                  row.status.equals(cheque.status),
            ))
            .write(values);
    if (updated != 1) {
      throw StateError(
        l10n(
          'تغيّرت حالة الشيك أثناء العملية',
          'Cheque status changed during the operation',
        ),
      );
    }
    await _auditCheque(cheque.merchantId, cheque.branchId, cheque.id, status);
  }

  Future<void> _auditCheque(
    String merchantId,
    String branchId,
    String chequeId,
    PaymentChequeStatus status,
  ) async {
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: Value(branchId),
            action: 'cheque_${status.name}',
            entityType: 'cheque',
            entityId: chequeId,
          ),
        );
  }

  @override
  Future<List<PaymentTarget>> getPaymentTargets({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return PaymentAllocator(_db).targets((
      merchantId: merchantId,
      branchId: branchId,
      partyType: partyType,
      partyId: partyId,
    ));
  }

  @override
  Future<Currency> getPaymentCurrency(String merchantId) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
    );
    return PaymentAllocator(_db).currencyFor(merchantId);
  }

  @override
  Future<void> createPaymentSchedule({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
    required String invoiceId,
    required List<PaymentInstallmentDraft> installments,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return PaymentAllocator(_db).createSchedule(
      (
        merchantId: merchantId,
        branchId: branchId,
        partyType: partyType,
        partyId: partyId,
      ),
      invoiceId,
      List<PaymentInstallmentDraft>.of(installments, growable: false),
    );
  }

  @override
  Future<PaymentAllocationSummary?> getPaymentAllocationSummary(
    String paymentId, {
    required String merchantId,
    required String branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    return PaymentAllocator(_db).summary(paymentId, merchantId, branchId);
  }

  @override
  Future<List<PartyTransaction>> getPartyTransactions(
    String partyId,
    PartyType partyType, {
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    final query = _db.select(_db.partyTransactions)
      ..where(
        (t) =>
            t.partyId.equals(partyId) &
            t.partyType.equals(partyType.toDbString()),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    if (merchantId != null) query.where((t) => t.merchantId.equals(merchantId));
    if (branchId != null) query.where((t) => t.branchId.equals(branchId));

    final entries = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      entries.map((entry) => entry.merchantId),
    );

    // Map and attach moneyAccountName if available
    final List<PartyTransaction> result = [];
    for (final entry in entries) {
      String? accountName;
      if (entry.moneyAccountId != null) {
        final acc = await (_db.select(
          _db.moneyAccounts,
        )..where((m) => m.id.equals(entry.moneyAccountId!))).getSingleOrNull();
        accountName = acc?.name;
      }

      result.add(
        PartyTransaction(
          id: entry.id,
          merchantId: entry.merchantId,
          branchId: entry.branchId,
          partyType: PartyType.fromString(entry.partyType),
          partyId: entry.partyId,
          transactionType: PartyTransactionType.fromString(
            entry.transactionType,
          ),
          amount: Money(
            entry.amount,
            currency: currencies[entry.merchantId] ?? Currency.egp,
          ),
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
  Future<Money> getTotalReceivables({
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    var query = _db.select(_db.customers)
      ..where(
        (c) => c.isActive.equals(true) & c.currentBalance.isBiggerThanValue(0),
      );
    if (merchantId != null) {
      query = query..where((c) => c.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((c) => c.branchId.equals(branchId));
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, c) => sum + c.currentBalance);
    final currency = await resolveMerchantCurrency(
      _db,
      merchantId ?? (list.isNotEmpty ? list.first.merchantId : null),
    );
    return Money(totalUnits, currency: currency);
  }

  @override
  Future<Money> getTotalPayables({String? merchantId, String? branchId}) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    var query = _db.select(_db.suppliers)
      ..where(
        (s) => s.isActive.equals(true) & s.currentBalance.isBiggerThanValue(0),
      );
    if (merchantId != null) {
      query = query..where((s) => s.merchantId.equals(merchantId));
    }
    if (branchId != null) query.where((s) => s.branchId.equals(branchId));
    final list = await query.get();
    final totalUnits = list.fold<int>(0, (sum, s) => sum + s.currentBalance);
    final currency = await resolveMerchantCurrency(
      _db,
      merchantId ?? (list.isNotEmpty ? list.first.merchantId : null),
    );
    return Money(totalUnits, currency: currency);
  }

  @override
  Future<void> seedDefaultPartiesIfEmpty(String merchantId, String branchId) =>
      _db.transaction(() async {
        await BranchParties(_db).requireBranch(merchantId, branchId);
        final walkInCustomer =
            await (_db.select(_db.customers)..where(
                  (c) =>
                      c.merchantId.equals(merchantId) &
                      c.branchId.equals(branchId) &
                      c.isWalkIn.equals(true),
                ))
                .getSingleOrNull();
        if (walkInCustomer == null) {
          await _db
              .into(_db.customers)
              .insert(
                CustomersCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: merchantId,
                  branchId: Value(branchId),
                  isWalkIn: const Value(true),
                  name: l10n('عميل نقدي عام', 'Walk-in Cash Customer'),
                  phone: const Value(''),
                  notes: Value(
                    l10n(
                      'العميل الافتراضي للمبيعات النقدية السريعة',
                      'Default customer for quick cash sales',
                    ),
                  ),
                ),
              );
        }

        final account =
            await (_db.select(_db.moneyAccounts)
                  ..where(
                    (m) =>
                        m.merchantId.equals(merchantId) &
                        m.branchId.equals(branchId),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (account == null) {
          final merchantRow = await (_db.select(
            _db.merchants,
          )..where((m) => m.id.equals(merchantId))).getSingleOrNull();
          final currency = Currency.fromCode(merchantRow?.currency);
          await _saveMoneyAccountInternal(
            MoneyAccount(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              name: l10n('درج الكاشير الرئيسي', 'Main Cash Drawer'),
              type: MoneyAccountType.cash,
              openingBalance: Money.zero(currency: currency),
              currentBalance: Money.zero(currency: currency),
              isDefault: true,
            ),
          );
          await _saveMoneyAccountInternal(
            MoneyAccount(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              name: l10n('محفظة إلكترونية / تحويل', 'E-Wallet / Transfer'),
              type: MoneyAccountType.wallet,
              openingBalance: Money.zero(currency: currency),
              currentBalance: Money.zero(currency: currency),
            ),
          );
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
    await _authorizer?.requireCapability(
      AppCapability.manageParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (!amount.isPositive ||
        fromAccountId == toAccountId ||
        transactionId?.trim().isEmpty == true) {
      throw ArgumentError(
        l10n(
          'التحويل يحتاج مبلغًا موجبًا وحسابين مختلفين',
          'Transfer requires a positive amount and two different accounts',
        ),
      );
    }
    final transferId = transactionId ?? _uuid.v4();
    final gateway = _postingGateway;
    if (gateway == null) {
      // Unwired (unit tests without a posting session): pre-gateway behaviour.
      await _applyTransfer(
        transferId: transferId,
        merchantId: merchantId,
        branchId: branchId,
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        amount: amount,
        referenceNumber: referenceNumber,
        notes: notes,
      );
      return;
    }
    // A transfer retried after a lost response carries the same identity and
    // content, so the gateway replays its durable receipt instead of posting
    // the two legs again; edited content under the same id is refused.
    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              fromAccountId,
              toAccountId,
              amount.minorUnits,
              amount.currency.code,
              referenceNumber,
              notes,
            ]),
          ),
        )
        .toString();
    await gateway.post(
      PostingRequest(
        transactionId: transferId,
        action: moneyTransferAction,
        payloadHash: payloadHash,
        merchantId: merchantId,
        branchId: branchId,
      ),
      (context) => _applyTransfer(
        transferId: transferId,
        merchantId: merchantId,
        branchId: branchId,
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        amount: amount,
        referenceNumber: referenceNumber,
        notes: notes,
        actorId: context.actorId,
        deviceId: context.deviceId,
        sessionId: context.sessionId,
      ),
    );
  }

  Future<PostingCommit> _applyTransfer({
    required String transferId,
    required String merchantId,
    required String branchId,
    required String fromAccountId,
    required String toAccountId,
    required Money amount,
    String? referenceNumber,
    String? notes,
    String? actorId,
    String? deviceId,
    String? sessionId,
  }) => _db.transaction(() async {
    final existing = await (_db.select(
      _db.moneyTransfers,
    )..where((row) => row.id.equals(transferId))).getSingleOrNull();
    if (existing != null) {
      final legs =
          await (_db.select(_db.moneyAccountMovements)..where(
                (row) =>
                    row.transactionId.equals(transferId) &
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.kind.equals('transfer'),
              ))
              .get();
      if (existing.merchantId == merchantId &&
          existing.branchId == branchId &&
          existing.fromAccountId == fromAccountId &&
          existing.toAccountId == toAccountId &&
          existing.amount == amount.minorUnits &&
          existing.referenceNumber == referenceNumber &&
          existing.notes == notes &&
          legs.length == 2 &&
          legs.every((leg) => leg.currency == amount.currency.code) &&
          legs.any(
            (leg) =>
                leg.accountId == fromAccountId &&
                leg.signedAmount == -amount.minorUnits,
          ) &&
          legs.any(
            (leg) =>
                leg.accountId == toAccountId &&
                leg.signedAmount == amount.minorUnits,
          )) {
        return const PostingCommit(effects: {});
      }
      throw StateError(
        l10n(
          'معرّف التحويل مستخدم لعملية مختلفة',
          'Transfer ID is already used for a different operation',
        ),
      );
    }

    final now = DateTime.now();
    final ledger = MoneyAccountLedger(_db);
    await ledger.post(
      merchantId: merchantId,
      branchId: branchId,
      accountId: fromAccountId,
      transactionId: transferId,
      kind: 'transfer',
      signedAmount: -amount.minorUnits,
      currency: amount.currency.code,
      effectiveAt: now,
      actorId: actorId,
      deviceId: deviceId,
      sessionId: sessionId,
    );
    await ledger.post(
      merchantId: merchantId,
      branchId: branchId,
      accountId: toAccountId,
      transactionId: transferId,
      kind: 'transfer',
      signedAmount: amount.minorUnits,
      currency: amount.currency.code,
      effectiveAt: now,
      actorId: actorId,
      deviceId: deviceId,
      sessionId: sessionId,
    );

    // 3. Record transfer entry
    await _db
        .into(_db.moneyTransfers)
        .insert(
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

    // 4. Audit log, attributed to the staff member who posted the transfer.
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: Value(branchId),
            userId: Value(actorId ?? 'system'),
            action: 'money_transferred',
            entityType: 'money_transfer',
            entityId: transferId,
            detailsJson: Value(
              '{"from":"$fromAccountId","to":"$toAccountId","amount":${amount.minorUnits}}',
            ),
          ),
        );
    final postedLegs =
        await (_db.select(_db.moneyAccountMovements)..where(
              (row) =>
                  row.transactionId.equals(transferId) &
                  row.merchantId.equals(merchantId) &
                  row.branchId.equals(branchId) &
                  row.kind.equals('transfer'),
            ))
            .get();
    return PostingCommit(
      effectiveAt: now,
      effects: {
        'money_transfer': {
          'id': transferId,
          'merchant_id': merchantId,
          'branch_id': branchId,
          'from_account_id': fromAccountId,
          'to_account_id': toAccountId,
          'amount': amount.minorUnits,
          'currency': amount.currency.code,
          'reference_number': referenceNumber,
          'notes': notes,
          'created_at': now.toUtc().toIso8601String(),
        },
        'money_account_movements': [for (final leg in postedLegs) leg.toJson()],
      },
    );
  });

  @override
  Future<List<MoneyTransfer>> getMoneyTransfers({
    String? merchantId,
    String? branchId,
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.viewParties,
      merchantId: merchantId,
      branchId: branchId,
    );
    final fromAcc = _db.alias(_db.moneyAccounts, 'from_acc');
    final toAcc = _db.alias(_db.moneyAccounts, 'to_acc');

    final query = _db.select(_db.moneyTransfers).join([
      leftOuterJoin(
        fromAcc,
        fromAcc.id.equalsExp(_db.moneyTransfers.fromAccountId),
      ),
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
    final currencies = await resolveMerchantCurrencies(
      _db,
      rows.map((row) => row.readTable(_db.moneyTransfers).merchantId),
    );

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
        amount: Money(
          transfer.amount,
          currency: currencies[transfer.merchantId] ?? Currency.egp,
        ),
        referenceNumber: transfer.referenceNumber,
        notes: transfer.notes,
        createdAt: transfer.createdAt,
      );
    }).toList();
  }

  Customer _mapCustomerEntryToDomain(
    CustomerEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return Customer(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      isWalkIn: entry.isWalkIn,
      name: entry.name,
      phone: entry.phone,
      address: entry.address,
      notes: entry.notes,
      creditLimit: entry.creditLimit != null
          ? Money(entry.creditLimit!, currency: currency)
          : null,
      openingBalance: Money(entry.openingBalance, currency: currency),
      currentBalance: Money(entry.currentBalance, currency: currency),
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  Supplier _mapSupplierEntryToDomain(
    SupplierEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return Supplier(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      name: entry.name,
      phone: entry.phone,
      address: entry.address,
      contactPerson: entry.contactPerson,
      notes: entry.notes,
      openingBalance: Money(entry.openingBalance, currency: currency),
      currentBalance: Money(entry.currentBalance, currency: currency),
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  MoneyAccount _mapMoneyAccountEntryToDomain(
    MoneyAccountEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return MoneyAccount(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      name: entry.name,
      type: MoneyAccountType.fromString(entry.type),
      openingBalance: Money(entry.openingBalance, currency: currency),
      currentBalance: Money(entry.currentBalance, currency: currency),
      isDefault: entry.isDefault,
      isActive: entry.isActive,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }
}
