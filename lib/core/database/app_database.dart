import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'connection/connection.dart' as impl;
import 'migrations/database_migration_exception.dart';
import 'tables/merchants_table.dart';
import 'tables/branches_table.dart';
import 'tables/devices_table.dart';
import 'tables/users_table.dart';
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
import 'tables/document_counters_table.dart';
import 'tables/posting_receipts_table.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Merchants,
    Branches,
    Devices,
    Users,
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
    PostingDeviceSequences,
    StockCounts,
    StockCountItems,
    StockCountLocks,
    MoneyAccountMovements,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? impl.connect());

  AppDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 7;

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
    },
    onUpgrade: (m, from, to) async {
      try {
        await _snapshot();
        await transaction(() async {
          final current = await customSelect('PRAGMA user_version').getSingle();
          final currentVersion = current.read<int>('user_version');
          if (currentVersion == to) return;
          if (currentVersion != from || from < 1 || from > 6 || to != 7) {
            throw StateError('Unsupported database migration $from to $to.');
          }

          if (from >= 4) await _validateHistoricalSchema(from);
          if (from < 5) {
            final existingTables = from < 4
                ? await _restoreLegacyTables(m, from)
                : _v5Columns.keys.toSet();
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
          await m.createTable(moneyAccountMovements);
          await _createV7Indexes();
          final integrity = await customSelect('PRAGMA integrity_check').get();
          final foreignKeys = await customSelect('PRAGMA foreign_key_check')
              .get();
          if (integrity.length != 1 ||
              integrity.single.data.values.single != 'ok' ||
              foreignKeys.isNotEmpty) {
            throw StateError('Database integrity or foreign key check failed.');
          }
          await customStatement('PRAGMA user_version = 7');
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
    },
  );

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

  Future<void> _validateHistoricalSchema(int version) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    ).get();
    final names = rows.map((row) => row.read<String>('name')).toSet();
    final tables = allTables
        .where(
          (t) => !{
            'money_account_movements',
            if (version < 6) ...{
              'stock_counts',
              'stock_count_items',
              'stock_count_locks',
            },
          }.contains(t.actualTableName),
        )
        .toList();
    if (names.length != tables.length ||
        !names.containsAll(tables.map((table) => table.actualTableName))) {
      throw StateError('Unexpected version $version database table set.');
    }
    for (final table in tables) {
      await _validateHistoricalColumns(table, includeV5: version >= 5);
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
    return names;
  }

  Future<void> _validateHistoricalColumns(
    TableInfo<Table, Object?> table, {
    int legacyMilestone = 28,
    bool includeV5 = false,
  }) async {
    final name = table.actualTableName;
    final omitted = {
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
