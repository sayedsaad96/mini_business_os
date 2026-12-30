import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../time/business_time_zone.dart';
import 'connection/connection.dart' as impl;
import 'migrations/database_migration_exception.dart';
import 'tables/merchants_table.dart';
import 'tables/merchant_settings_table.dart';
import 'tables/branches_table.dart';
import 'tables/devices_table.dart';
import 'tables/users_table.dart';
import 'tables/user_branch_memberships_table.dart';
import 'tables/staff_policy_overrides_table.dart';
import 'tables/staff_pin_attempts_table.dart';
import 'tables/audit_logs_table.dart';
import 'tables/categories_table.dart';
import 'tables/units_table.dart';
import 'tables/products_table.dart';
import 'tables/product_units_table.dart';
import 'tables/stock_levels_table.dart';
import 'tables/stock_movements_table.dart';
import 'tables/stock_counts_table.dart';
import 'tables/customers_table.dart';
import 'tables/suppliers_table.dart';
import 'tables/money_accounts_table.dart';
import 'tables/money_account_movements_table.dart';
import 'tables/party_transactions_table.dart';
import 'tables/payment_allocations_table.dart';
import 'tables/payment_cheques_table.dart';
import 'tables/payment_schedule_items_table.dart';
import 'tables/payment_schedules_table.dart';
import 'tables/sales_table.dart';
import 'tables/sale_items_table.dart';
import 'tables/payments_table.dart';
import 'tables/purchases_table.dart';
import 'tables/purchase_items_table.dart';
import 'tables/purchase_payments_table.dart';
import 'tables/expenses_table.dart';
import 'tables/money_transfers_table.dart';
import 'tables/cash_shifts_table.dart';
import 'tables/returns_table.dart';
import 'tables/return_items_table.dart';
import 'tables/policy_limits_table.dart';
import 'tables/approval_requests_table.dart';
import 'tables/sync_outbox_table.dart';
import 'tables/sync_pull_cursors_table.dart';
import 'tables/sync_meta_table.dart';
import 'tables/document_counters_table.dart';
import 'tables/posting_receipts_table.dart';
import 'tables/posting_approvals_table.dart';
import 'tables/invoice_revisions_table.dart';
import 'tables/commercial_records_table.dart';
import 'tables/warehouses_table.dart';
import 'tables/manufacturing_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Merchants,
    MerchantSettings,
    Branches,
    Devices,
    Users,
    UserBranchMemberships,
    StaffPolicyOverrides,
    StaffPinAttempts,
    AuditLogs,
    Categories,
    Units,
    Products,
    ProductUnits,
    StockLevels,
    StockMovements,
    Customers,
    Suppliers,
    MoneyAccounts,
    PartyTransactions,
    Sales,
    SaleItems,
    Payments,
    Purchases,
    PurchaseItems,
    PurchasePayments,
    Expenses,
    MoneyTransfers,
    CashShifts,
    Returns,
    ReturnItems,
    PolicyLimits,
    ApprovalRequests,
    SyncOutbox,
    DocumentCounters,
    IssuedDocumentNumbers,
    PostingReceipts,
    PostingApprovals,
    InvoiceRevisions,
    PostingDeviceSequences,
    StockCounts,
    StockCountItems,
    StockCountLocks,
    MoneyAccountMovements,
    PaymentSchedules,
    PaymentScheduleItems,
    PaymentAllocations,
    PaymentCheques,
    SyncPullCursors,
    SyncMeta,
    CommercialRecords,
    Warehouses,
    WarehouseStockLevels,
    WarehouseTransfers,
    BillOfMaterials,
    BomItems,
    ProductionOrders,
    ProductionOrderMaterials,
    ProductionOrderCosts,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? impl.connect());

  AppDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 39;

  String? _backupPath;
  String? _databasePath;
  static const _v5Columns = {
    'stock_levels': {'inventory_value', 'needs_valuation_review'},
    'stock_movements': {'inventory_value_delta'},
    'sale_items': {'issued_inventory_value'},
    'return_items': {
      'source_invoice_item_id',
      'quantity_scale',
      'allocated_inventory_value',
    },
  };

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      final existing = await customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
      ).get();
      if (existing.isNotEmpty) {
        await _snapshot();
        throw _recovery('Unversioned database has existing tables.');
      }
      await m.createAll();
      await _createV6Indexes();
      await _createV7Indexes();
      await _createV8Indexes();
      await _createV9Indexes();
      await _createV10Indexes();
      await _createV39Indexes();
    },
    onUpgrade: (m, from, to) async {
      try {
        await _snapshot();
        await transaction(() async {
          final current = await customSelect('PRAGMA user_version').getSingle();
          final currentVersion = current.read<int>('user_version');
          if (currentVersion == to) return;
          if (currentVersion != from || from < 1 || from > 38 || to != 39) {
            throw StateError('Unsupported database migration $from to $to.');
          }

          if (from >= 4) await _validateHistoricalSchema(from);
          Set<String>? legacyTables;
          if (from < 5) {
            final existingTables = from < 4
                ? await _restoreLegacyTables(m, from)
                : _v5Columns.keys.toSet();
            if (from < 4) legacyTables = existingTables;
            if (from < 4) {
              await m.createTable(documentCounters);
              await m.createTable(issuedDocumentNumbers);
              await m.createTable(postingReceipts);
              await m.createTable(postingDeviceSequences);
            }
            if (existingTables.contains('stock_levels')) {
              await m.addColumn(stockLevels, stockLevels.inventoryValue);
              await m.addColumn(stockLevels, stockLevels.needsValuationReview);
              await customStatement(
                'UPDATE stock_levels SET needs_valuation_review = 1 WHERE current_quantity_value != 0',
              );
            }
            if (existingTables.contains('stock_movements')) {
              await m.addColumn(
                stockMovements,
                stockMovements.inventoryValueDelta,
              );
            }
            if (existingTables.contains('sale_items')) {
              await m.addColumn(saleItems, saleItems.issuedInventoryValue);
            }
            if (existingTables.contains('return_items')) {
              await m.addColumn(returnItems, returnItems.sourceInvoiceItemId);
              await m.addColumn(returnItems, returnItems.quantityScale);
              await m.addColumn(
                returnItems,
                returnItems.allocatedInventoryValue,
              );
            }
          }
          if (from < 6) {
            await m.createTable(stockCounts);
            await m.createTable(stockCountItems);
            await m.createTable(stockCountLocks);
            await _createV6Indexes();
          }
          if (from < 7) {
            await m.createTable(moneyAccountMovements);
            await _createV7Indexes();
          }
          if (from < 8 &&
              (legacyTables == null || legacyTables.contains('customers'))) {
            await m.addColumn(customers, customers.branchId);
            await m.addColumn(customers, customers.isWalkIn);
          }
          if (from < 8 &&
              (legacyTables == null || legacyTables.contains('suppliers'))) {
            await m.addColumn(suppliers, suppliers.branchId);
          }
          if (from < 8) {
            await inferLegacyPartyBranches();
            await _createV8Indexes();
          }
          if (from < 9 &&
              (legacyTables == null || legacyTables.contains('products'))) {
            await m.addColumn(products, products.branchId);
          }
          if (from < 9 &&
              (legacyTables == null || legacyTables.contains('units'))) {
            await m.addColumn(units, units.branchId);
            await m.addColumn(units, units.legacySourceId);
          }
          if (from < 9 &&
              (legacyTables == null || legacyTables.contains('categories'))) {
            await m.addColumn(categories, categories.branchId);
          }
          if (from < 9) {
            await inferLegacyCatalogBranches();
            await _createV9Indexes();
          }
          if (from < 10 &&
              (legacyTables == null ||
                  legacyTables.contains('party_transactions'))) {
            await m.addColumn(
              partyTransactions,
              partyTransactions.paymentRequestHash,
            );
          }
          if (from < 10) {
            await m.createTable(paymentSchedules);
            await m.createTable(paymentScheduleItems);
            await m.createTable(paymentAllocations);
            await _createV10Indexes();
          }
          if (from < 11) await m.createTable(paymentCheques);
          if (from < 12) await m.createTable(staffPinAttempts);
          if (from < 13) {
            await m.createTable(postingApprovals);
            if (legacyTables == null || legacyTables.contains('policy_limits')) {
              await m.addColumn(policyLimits, policyLimits.revision);
            }
          }
          if (from < 14) await m.createTable(invoiceRevisions);
          if (from >= 14 && from < 18) {
            await m.addColumn(invoiceRevisions, invoiceRevisions.creditAmount);
            await m.addColumn(invoiceRevisions, invoiceRevisions.taxCreditAmount);
          }
          if (from >= 14 && from < 20) {
            await m.addColumn(
              invoiceRevisions,
              invoiceRevisions.customerBalanceCreditAmount,
            );
          }
          if (from >= 14 && from < 21) {
            await m.addColumn(invoiceRevisions, invoiceRevisions.refundAmount);
          }
          if (from >= 14 && from < 22) {
            await m.addColumn(
              invoiceRevisions,
              invoiceRevisions.supplierBalanceCreditAmount,
            );
          }
          if (from < 15 &&
              (legacyTables == null || legacyTables.contains('sale_items'))) {
            await m.addColumn(saleItems, saleItems.invoiceDiscountShare);
            await m.addColumn(saleItems, saleItems.lineTaxAmount);
          }
          if (from < 15 &&
              (legacyTables == null || legacyTables.contains('purchase_items'))) {
            await m.addColumn(purchaseItems, purchaseItems.invoiceDiscountShare);
            await m.addColumn(purchaseItems, purchaseItems.lineTaxAmount);
          }
          if (from < 16 && (legacyTables == null || legacyTables.contains('return_items'))) {
            await m.addColumn(returnItems, returnItems.lineTaxAmount);
          }
          if (from < 17 && (legacyTables == null || legacyTables.contains('sale_items'))) {
            for (final column in [saleItems.taxMode, saleItems.taxRateBasisPoints,
                saleItems.unitNetPrice, saleItems.unitGrossPrice, saleItems.lineNetAmount]) {
              await m.addColumn(saleItems, column);
            }
          }
          if (from < 17 && (legacyTables == null || legacyTables.contains('purchase_items'))) {
            for (final column in [purchaseItems.taxMode, purchaseItems.taxRateBasisPoints,
                purchaseItems.unitNetPrice, purchaseItems.unitGrossPrice, purchaseItems.lineNetAmount]) {
              await m.addColumn(purchaseItems, column);
            }
          }
          if (from < 32) await m.addColumn(branches, branches.businessTimeZone);
          if (from < 33) await m.createTable(syncPullCursors);
          if (from < 34) {
            if (legacyTables == null || legacyTables.contains('users')) {
              await m.addColumn(users, users.disabledAt);
              await m.addColumn(users, users.policyVersion);
            }
            if (legacyTables == null ||
                legacyTables.contains('sync_outbox')) {
              await m.addColumn(syncOutbox, syncOutbox.actorId);
              await m.addColumn(syncOutbox, syncOutbox.revocationWindow);
              await m.addColumn(syncOutbox, syncOutbox.windowUncertain);
              await m.addColumn(syncOutbox, syncOutbox.windowNote);
            }
            await m.createTable(syncMeta);
          }
          if (from < 35) {
            await m.createTable(userBranchMemberships);
            await m.createTable(staffPolicyOverrides);
            if (legacyTables == null || legacyTables.contains('users')) {
              await m.addColumn(users, users.mustChangePin);
              await m.addColumn(users, users.pinUpdatedAt);
            }
            // Backfill explicit memberships only for non-null valid branches.
            // A null branch_id NEVER grants implicit all-branch access.
            await customStatement('''
              INSERT OR IGNORE INTO user_branch_memberships (user_id, merchant_id, branch_id, created_at)
              SELECT u.id, u.merchant_id, u.branch_id, u.created_at
              FROM users u
              JOIN branches b ON b.id = u.branch_id AND b.merchant_id = u.merchant_id
              WHERE u.branch_id IS NOT NULL
            ''');
          }
          if (from < 36) {
            if (legacyTables == null ||
                legacyTables.contains('approval_requests')) {
              await m.addColumn(
                approvalRequests,
                approvalRequests.transactionId,
              );
              await m.addColumn(
                approvalRequests,
                approvalRequests.revisionNumber,
              );
              await m.addColumn(approvalRequests, approvalRequests.payloadHash);
              await m.addColumn(
                approvalRequests,
                approvalRequests.policyVersion,
              );
              await m.addColumn(approvalRequests, approvalRequests.expiresAt);
              await m.addColumn(
                approvalRequests,
                approvalRequests.reviewerDeviceId,
              );
              await m.addColumn(
                approvalRequests,
                approvalRequests.emergencyOverride,
              );
              await m.addColumn(approvalRequests, approvalRequests.consumedAt);
              await m.addColumn(
                approvalRequests,
                approvalRequests.consumedTransactionId,
              );
            }
          }
          if (from < 37) {
            await m.createTable(merchantSettings);
            if (legacyTables == null || legacyTables.contains('products')) {
              await m.addColumn(products, products.isTaxable);
            }
          }
          if (from < 38) await m.createTable(commercialRecords);
          if (from < 39) {
            await m.createTable(warehouses);
            await m.createTable(warehouseStockLevels);
            await m.createTable(warehouseTransfers);
            await m.createTable(billOfMaterials);
            await m.createTable(bomItems);
            await m.createTable(productionOrders);
            await m.createTable(productionOrderMaterials);
            await m.createTable(productionOrderCosts);
            if (legacyTables == null || legacyTables.contains('products')) {
              await m.addColumn(products, products.itemType);
              await m.addColumn(products, products.isSellable);
              await m.addColumn(products, products.reorderLevelValue);
            }
            if (from >= 37) {
              await m.addColumn(
                merchantSettings,
                merchantSettings.manufacturingEnabled,
              );
              await m.addColumn(
                merchantSettings,
                merchantSettings.multiWarehouseEnabled,
              );
            }
            if (legacyTables == null ||
                legacyTables.contains('stock_movements')) {
              await m.addColumn(stockMovements, stockMovements.warehouseId);
            }
            await _createV39Indexes();
          }
          final integrity = await customSelect('PRAGMA integrity_check').get();
          final foreignKeys = await customSelect('PRAGMA foreign_key_check')
              .get();
          if (integrity.length != 1 ||
              integrity.single.data.values.single != 'ok' ||
              foreignKeys.isNotEmpty) {
            throw StateError('Database integrity or foreign key check failed.');
          }
          await customStatement('PRAGMA user_version = 39');
        });
      } catch (error) {
        throw _recovery('Upgrade stopped without committing changes: $error');
      }
    },
    beforeOpen: (details) async {
      if ((details.versionBefore ?? 0) > schemaVersion) {
        await _snapshot();
        throw _recovery('This database was created by a newer application.');
      }
      await _createPerformanceIndexes();
    },
  );

  Future<void> _createPerformanceIndexes() async {
    const indexes = [
      'sales_scope_date ON sales (merchant_id, branch_id, created_at)',
      'sales_merchant_date ON sales (merchant_id, created_at)',
      'sale_items_sale ON sale_items (sale_id)',
      'payments_scope_date ON payments (merchant_id, branch_id, created_at)',
      'returns_scope_date ON returns (merchant_id, return_type, created_at)',
      'return_items_return ON return_items (return_id)',
      'product_units_product ON product_units (product_id)',
    ];
    for (final index in indexes) {
      await customStatement('CREATE INDEX IF NOT EXISTS $index');
    }
  }

  Future<void> _createV39Indexes() async {
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS warehouse_stock_unique ON warehouse_stock_levels (merchant_id, branch_id, warehouse_id, product_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS warehouses_scope ON warehouses (merchant_id, branch_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS warehouse_transfers_scope ON warehouse_transfers (merchant_id, branch_id, created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS bom_scope ON bill_of_materials (merchant_id, branch_id, output_product_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS production_orders_scope ON production_orders (merchant_id, branch_id, status, created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS stock_movements_warehouse ON stock_movements (merchant_id, branch_id, warehouse_id)',
    );
  }

  Future<void> _createV6Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS stock_count_locks_count_id ON stock_count_locks (count_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS stock_movements_scope ON stock_movements (merchant_id, branch_id, product_id)',
    );
  }

  Future<void> _createV7Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS money_account_movements_scope ON money_account_movements (merchant_id, branch_id, account_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS money_account_movements_transaction ON money_account_movements (transaction_id)',
    );
  }

  Future<void> _createV8Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS customers_scope ON customers (merchant_id, branch_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS suppliers_scope ON suppliers (merchant_id, branch_id)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS customers_walk_in_scope ON customers (merchant_id, branch_id) WHERE is_walk_in = 1 AND branch_id IS NOT NULL',
    );
  }

  Future<void> _createV9Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS products_catalog_scope ON products (merchant_id, branch_id, barcode)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS units_catalog_scope ON units (merchant_id, branch_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS categories_catalog_scope ON categories (merchant_id, branch_id)',
    );
  }

  Future<void> _createV10Indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS payment_allocations_invoice ON payment_allocations (party_type, invoice_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS payment_allocations_payment ON payment_allocations (payment_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS payment_schedule_items_scope ON payment_schedule_items (schedule_id, due_date)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS party_transactions_party_scope ON party_transactions (merchant_id, branch_id, party_type, party_id, created_at)',
    );
  }

  /// Assigns legacy parties only when all typed evidence agrees on a valid branch.
  Future<void> inferLegacyPartyBranches() async {
    for (final customer in [true, false]) {
      final table = customer ? 'customers' : 'suppliers';
      final kind = customer ? 'customer' : 'supplier';
      final documents = customer ? 'sales' : 'purchases';
      final partyColumn = customer ? 'customer_id' : 'supplier_id';
      final returnType = customer ? 'sale_return' : 'purchase_return';
      await customStatement('''
        WITH evidence(party_id, merchant_id, branch_id) AS (
          SELECT $partyColumn, merchant_id, branch_id FROM $documents
          UNION ALL SELECT party_id, merchant_id, branch_id FROM party_transactions
            WHERE party_type = '$kind'
          UNION ALL SELECT party_id, merchant_id, branch_id FROM returns
            WHERE return_type = '$returnType'
          UNION ALL SELECT entity_id, merchant_id, branch_id FROM audit_logs
            WHERE entity_type = '$kind' AND action = '${kind}_created'
              AND branch_id IS NOT NULL AND branch_id != '' AND branch_id != 'system'
        ), confirmed AS (
          SELECT p.id, MIN(e.branch_id) AS branch_id
          FROM evidence e
          JOIN $table p ON p.id = e.party_id AND p.branch_id IS NULL
          LEFT JOIN branches b ON b.id = e.branch_id AND b.merchant_id = p.merchant_id
          WHERE 1 = 1 ${customer ? "AND p.id != 'cust-general-cash'" : ''}
          GROUP BY p.id
          HAVING COUNT(DISTINCT e.branch_id) = 1
            AND SUM(CASE WHEN e.merchant_id != p.merchant_id OR b.id IS NULL THEN 1 ELSE 0 END) = 0
        )
        UPDATE $table AS p SET branch_id = confirmed.branch_id
        FROM confirmed WHERE confirmed.id = p.id
      ''');
    }
  }

  /// Assigns only products with unanimous valid historical branch evidence.
  Future<void> inferLegacyCatalogBranches() async {
    final candidates = await customSelect('''
      WITH evidence(product_id, merchant_id, branch_id) AS (
        SELECT product_id, merchant_id, branch_id FROM stock_levels
        UNION ALL SELECT product_id, merchant_id, branch_id FROM stock_movements
        UNION ALL SELECT i.product_id, d.merchant_id, d.branch_id FROM sale_items i JOIN sales d ON d.id = i.sale_id
        UNION ALL SELECT i.product_id, d.merchant_id, d.branch_id FROM purchase_items i JOIN purchases d ON d.id = i.purchase_id
        UNION ALL SELECT i.product_id, d.merchant_id, d.branch_id FROM return_items i JOIN returns d ON d.id = i.return_id
        UNION ALL SELECT i.product_id, d.merchant_id, d.branch_id FROM stock_count_items i JOIN stock_counts d ON d.id = i.count_id
        UNION ALL SELECT entity_id, merchant_id, branch_id FROM audit_logs
          WHERE entity_type = 'product' AND action IN ('STOCK_ADJUSTMENT', 'STOCK_DAMAGE')
      )
      SELECT p.id, p.merchant_id, p.base_unit_id, p.category_id, MIN(e.branch_id) AS branch_id
      FROM products p JOIN evidence e ON e.product_id = p.id
      LEFT JOIN branches b ON b.id = e.branch_id AND b.merchant_id = p.merchant_id
      WHERE p.branch_id IS NULL
      GROUP BY p.id
      HAVING COUNT(DISTINCT e.branch_id) = 1
        AND SUM(CASE WHEN e.merchant_id IS NULL OR e.merchant_id != p.merchant_id OR b.id IS NULL THEN 1 ELSE 0 END) = 0
    ''').get();
    final unitRows = await customSelect('SELECT * FROM units').get();
    final categoryRows = await customSelect('SELECT * FROM categories').get();
    final links = await customSelect('SELECT * FROM product_units').get();
    final unitsById = {
      for (final row in unitRows) row.read<String>('id'): row.data,
    };
    final categoriesById = {
      for (final row in categoryRows) row.read<String>('id'): row.data,
    };
    final linksByProduct = <String, List<Map<String, Object?>>>{};
    for (final row in links) {
      linksByProduct
          .putIfAbsent(row.read<String>('product_id'), () => [])
          .add(row.data);
    }
    final cache = <String, String>{};
    Future<String> clone(
      String table,
      Map<String, Object?> source,
      String merchant,
      String branch,
    ) async {
      final original = source['id'] as String;
      final key =
          '$table:${merchant.length}:$merchant:${branch.length}:$branch:$original';
      if (cache.containsKey(key)) return cache[key]!;
      final existing = table == 'units' ? unitsById : categoriesById;
      var attempt = 0;
      late String id;
      do {
        id = const Uuid().v5(
          '6ba7b811-9dad-11d1-80b4-00c04fd430c8',
          '$key:${attempt++}',
        );
      } while (existing.containsKey(id));
      if (table == 'units') {
        await customStatement(
          'INSERT INTO units (id, merchant_id, branch_id, legacy_source_id, name, symbol, scale, created_at) SELECT ?, ?, ?, id, name, symbol, scale, created_at FROM units WHERE id = ?',
          [id, merchant, branch, original],
        );
      } else {
        await customStatement(
          'INSERT INTO categories (id, merchant_id, branch_id, name, description, created_at) SELECT ?, ?, ?, name, description, created_at FROM categories WHERE id = ?',
          [id, merchant, branch, original],
        );
      }
      existing[id] = {'id': id};
      return cache[key] = id;
    }

    for (final row in candidates) {
      final id = row.read<String>('id');
      final merchant = row.read<String>('merchant_id');
      final branch = row.read<String>('branch_id');
      final base = unitsById[row.read<String>('base_unit_id')];
      final categoryId = row.readNullable<String>('category_id');
      final category = categoryId == null ? null : categoriesById[categoryId];
      final productLinks = linksByProduct[id] ?? [];
      bool validUnit(Map<String, Object?>? unit) =>
          unit != null &&
          unit['merchant_id'] == merchant &&
          unit['branch_id'] == null &&
          (unit['scale'] as int) > 0;
      if (!validUnit(base) ||
          (categoryId != null &&
              (category == null ||
                  category['merchant_id'] != merchant ||
                  category['branch_id'] != null)) ||
          productLinks.any(
            (link) =>
                !validUnit(unitsById[link['unit_id']]) ||
                (link['conversion_factor'] as int) <= 0,
          )) {
        continue;
      }
      final newBase = await clone('units', base!, merchant, branch);
      final newCategory = category == null
          ? null
          : await clone('categories', category, merchant, branch);
      for (final link in productLinks) {
        final newUnit = await clone(
          'units',
          unitsById[link['unit_id']]!,
          merchant,
          branch,
        );
        await customStatement(
          'UPDATE product_units SET unit_id = ? WHERE id = ?',
          [newUnit, link['id']],
        );
      }
      await customStatement(
        'UPDATE products SET branch_id = ?, base_unit_id = ?, category_id = ? WHERE id = ?',
        [branch, newBase, newCategory, id],
      );
    }
  }

  Future<void> _validateHistoricalSchema(int version) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    ).get();
    // Tables introduced after this historical version. Tolerated on both
    // sides: an older database may still carry additive bookkeeping tables
    // (for example after a downgrade simulation), which the upgrade path
    // recreates idempotently.
    final futureTables = {
      if (version < 14) 'invoice_revisions',
      if (version < 13) 'posting_approvals',
      if (version < 12) 'staff_pin_attempts',
      if (version < 11) 'payment_cheques',
      if (version < 10) ...{
        'payment_allocations',
        'payment_schedules',
        'payment_schedule_items',
      },
      if (version < 7) 'money_account_movements',
      if (version < 6) ...{
        'stock_counts',
        'stock_count_items',
        'stock_count_locks',
      },
      if (version < 33) 'sync_pull_cursors',
      if (version < 34) 'sync_meta',
      if (version < 35) ...{
        'user_branch_memberships',
        'staff_policy_overrides',
      },
      if (version < 37) 'merchant_settings',
      if (version < 38) 'commercial_records',
      if (version < 39) ...{
        'warehouses',
        'warehouse_stock_levels',
        'warehouse_transfers',
        'bill_of_materials',
        'bom_items',
        'production_orders',
        'production_order_materials',
        'production_order_costs',
      },
    };
    final names =
        rows.map((row) => row.read<String>('name')).toSet()
          ..removeAll(futureTables);
    final tables = allTables
        .where((t) => !futureTables.contains(t.actualTableName))
        .toList();
    if (names.length != tables.length ||
        !names.containsAll(tables.map((table) => table.actualTableName))) {
      throw StateError('Unexpected version $version database table set.');
    }
    for (final table in tables) {
      await _validateHistoricalColumns(
        table,
        includeV5: version >= 5,
        includeV8: version >= 8,
        includeV9: version >= 9,
        includeV10: version >= 10,
        includeV13: version >= 13,
        includeV15: version >= 15,
        includeV16: version >= 16,
        includeV17: version >= 17,
        includeV18: version >= 18,
        includeV20: version >= 20,
        includeV21: version >= 21,
        includeV22: version >= 22,
        includeV32: version >= 32,
        includeV34: version >= 34,
        includeV35: version >= 35,
        includeV36: version >= 36,
        includeV37: version >= 37,
        includeV39: version >= 39,
      );
    }
  }

  Future<Set<String>> _restoreLegacyTables(Migrator m, int from) async {
    // Freeze the v3 order: future schema versions must add a new step,
    // rather than changing how historical table sets are recognized.
    final tables = <TableInfo<Table, Object?>>[
      merchants,
      branches,
      devices,
      users,
      auditLogs,
      categories,
      units,
      products,
      productUnits,
      stockLevels,
      stockMovements,
      customers,
      suppliers,
      moneyAccounts,
      partyTransactions,
      sales,
      saleItems,
      payments,
      purchases,
      purchaseItems,
      purchasePayments,
      expenses,
      moneyTransfers,
      cashShifts,
      returns,
      returnItems,
      policyLimits,
      approvalRequests,
      syncOutbox,
    ];
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    ).get();
    final names = rows.map((r) => r.read<String>('name')).toSet();
    final hasOutbox = names.remove('sync_outbox');
    final milestones = [5, 11, 15, 18, 21, 24, 26, 28];
    final matches = milestones.where((count) {
      final expected = tables.take(count).map((t) => t.actualTableName).toSet();
      return names.length == expected.length && names.containsAll(expected);
    }).toList();
    if (matches.length != 1 ||
        hasOutbox != (from >= 2) ||
        (from == 3 && matches.single != tables.length - 1)) {
      throw StateError('Unknown database table set for version $from.');
    }
    final count = matches.single;
    for (final table
        in tables.take(count).followedBy(hasOutbox ? [syncOutbox] : [])) {
      await _validateHistoricalColumns(table, legacyMilestone: count);
    }
    if (count < 28) await m.addColumn(users, users.branchId);
    if (count >= 18 && count < 26) {
      await m.addColumn(sales, sales.cancellationReason);
      await m.addColumn(sales, sales.cancelledAt);
    }
    if (count >= 21 && count < 26) {
      await m.addColumn(purchases, purchases.cancellationReason);
      await m.addColumn(purchases, purchases.cancelledAt);
    }
    for (final table in tables.skip(count).take(28 - count)) {
      await m.createTable(table);
    }
    if (!hasOutbox) await m.createTable(syncOutbox);
    if (hasOutbox) names.add('sync_outbox');
    return names;
  }

  Future<void> _validateHistoricalColumns(
    TableInfo<Table, Object?> table, {
    int legacyMilestone = 28,
    bool includeV5 = false,
    bool includeV8 = false,
    bool includeV9 = false,
    bool includeV10 = false,
    bool includeV13 = false,
    bool includeV15 = false,
    bool includeV16 = false,
    bool includeV17 = false,
    bool includeV18 = false,
    bool includeV20 = false,
    bool includeV21 = false,
    bool includeV22 = false,
    bool includeV32 = false,
    bool includeV34 = false,
    bool includeV35 = false,
    bool includeV36 = false,
    bool includeV37 = false,
    bool includeV39 = false,
  }) async {
    final name = table.actualTableName;
    final omitted = {
      if (!includeV32 && name == 'branches') 'business_time_zone',
      if (!includeV37 && name == 'products') 'is_taxable',
      if (!includeV39 && name == 'products') ...{
        'item_type',
        'is_sellable',
        'reorder_level_value',
      },
      if (!includeV39 && name == 'merchant_settings') ...{
        'manufacturing_enabled',
        'multi_warehouse_enabled',
      },
      if (!includeV39 && name == 'stock_movements') 'warehouse_id',
      if (!includeV34 && name == 'users') ...{'disabled_at', 'policy_version'},
      if (!includeV35 && name == 'users') ...{
        'must_change_pin',
        'pin_updated_at',
      },
      if (!includeV36 && name == 'approval_requests') ...{
        'transaction_id',
        'revision_number',
        'payload_hash',
        'policy_version',
        'expires_at',
        'reviewer_device_id',
        'emergency_override',
        'consumed_at',
        'consumed_transaction_id',
      },
      if (!includeV34 && name == 'sync_outbox') ...{
        'actor_id',
        'revocation_window',
        'window_uncertain',
        'window_note',
      },
      if (!includeV13 && name == 'policy_limits') 'revision',
      if (!includeV15 && (name == 'sale_items' || name == 'purchase_items')) ...{
        'invoice_discount_share',
        'line_tax_amount',
      },
      if (!includeV16 && name == 'return_items') 'line_tax_amount',
      if (!includeV17 && (name == 'sale_items' || name == 'purchase_items')) ...{
        'tax_mode', 'tax_rate_basis_points', 'unit_net_price', 'unit_gross_price', 'line_net_amount',
      },
      if (!includeV18 && name == 'invoice_revisions') ...{'credit_amount', 'tax_credit_amount'},
      if (!includeV20 && name == 'invoice_revisions') 'customer_balance_credit_amount',
      if (!includeV21 && name == 'invoice_revisions') 'refund_amount',
      if (!includeV22 && name == 'invoice_revisions') 'supplier_balance_credit_amount',
      if (!includeV8 && name == 'customers') ...{'branch_id', 'is_walk_in'},
      if (!includeV8 && name == 'suppliers') 'branch_id',
      if (!includeV9 && {'products', 'categories', 'units'}.contains(name))
        'branch_id',
      if (!includeV9 && name == 'units') 'legacy_source_id',
      if (!includeV10 && name == 'party_transactions') 'payment_request_hash',
      if (!includeV5) ...?_v5Columns[name],
      if (legacyMilestone < 28 && name == 'users') 'branch_id',
      if (legacyMilestone < 26 && (name == 'sales' || name == 'purchases')) ...{
        'cancellation_reason',
        'cancelled_at',
      },
    };
    final columns = {
      for (final column in table.$columns)
        if (!omitted.contains(column.$name)) column.$name: column,
    };
    final info = await customSelect('PRAGMA table_info("$name")').get();
    final actual = {for (final row in info) row.read<String>('name'): row};
    if (actual.length != columns.length ||
        !actual.keys.toSet().containsAll(columns.keys)) {
      throw StateError('Unexpected columns in $name.');
    }
    for (final entry in columns.entries) {
      final column = entry.value;
      final expectedType = switch (column.type) {
        DriftSqlType.string => 'TEXT',
        DriftSqlType.double => 'REAL',
        DriftSqlType.blob => 'BLOB',
        _ => 'INTEGER',
      };
      final row = actual[entry.key]!;
      if (row.read<String>('type').toUpperCase() != expectedType ||
          (row.read<int>('pk') > 0) != table.$primaryKey.contains(column)) {
        throw StateError('Unexpected definition of $name.${entry.key}.');
      }
    }
  }

  DatabaseMigrationException _recovery(String message) =>
      DatabaseMigrationException(
        _databasePath == null
            ? message
            : '$message Original database: $_databasePath',
        backupPath: _backupPath,
      );

  Future<void> _snapshot() async {
    try {
      final databases = await customSelect('PRAGMA database_list').get();
      final main = databases.firstWhere(
        (row) => row.read<String>('name') == 'main',
      );
      final path = main.read<String>('file');
      if (path.isEmpty) return;
      _databasePath = path;
      final backup = '$path.pre-migration-${const Uuid().v4()}.sqlite';
      await customStatement('VACUUM INTO ?', [backup]);
      _backupPath = backup;
    } catch (error) {
      throw _recovery(
        'Unable to create a consistent recovery snapshot: $error',
      );
    }
  }
}
