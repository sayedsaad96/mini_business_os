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
import 'tables/customers_table.dart';
import 'tables/suppliers_table.dart';
import 'tables/money_accounts_table.dart';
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
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? impl.connect());

  AppDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 3;

  String? _backupPath;
  String? _databasePath;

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
    },
    onUpgrade: (m, from, to) async {
      try {
        await _snapshot();
        await transaction(() async {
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
          final currentVersion =
              (await customSelect(
                    'PRAGMA user_version',
                  ).getSingle()).data.values.single
                  as int;
          if (currentVersion == 3) return;
          if (currentVersion != from) {
            throw StateError('Database version changed during migration.');
          }
          final rows = await customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
          ).get();
          final names = rows.map((r) => r.read<String>('name')).toSet();
          final hasOutbox = names.remove('sync_outbox');
          final milestones = [5, 11, 15, 18, 21, 24, 26, 28];
          final matches = milestones.where((count) {
            final expected = tables
                .take(count)
                .map((t) => t.actualTableName)
                .toSet();
            return names.length == expected.length &&
                names.containsAll(expected);
          }).toList();
          if (matches.length != 1 ||
              (from == 1 && hasOutbox) ||
              (from == 2 && !hasOutbox) ||
              (from != 1 && from != 2)) {
            throw StateError('Unknown database table set for version $from.');
          }
          final count = matches.single;
          for (final table
              in tables.take(count).followedBy(hasOutbox ? [syncOutbox] : [])) {
            final info = await customSelect(
              'PRAGMA table_info("${table.actualTableName}")',
            ).get();
            final actual = {
              for (final row in info) row.read<String>('name'): row,
            };
            final columns = {
              for (final column in table.$columns) column.$name: column,
            };
            if (count < 28 && table.actualTableName == 'users') {
              columns.remove('branch_id');
            }
            if (count < 26 &&
                (table.actualTableName == 'sales' ||
                    table.actualTableName == 'purchases')) {
              columns.remove('cancellation_reason');
              columns.remove('cancelled_at');
            }
            if (actual.length != columns.length ||
                !actual.keys.toSet().containsAll(columns.keys)) {
              throw StateError(
                'Unexpected columns in ${table.actualTableName}.',
              );
            }
            for (final entry in columns.entries) {
              final column = entry.value;
              final type = column.type;
              final expectedType = type == DriftSqlType.string
                  ? 'TEXT'
                  : type == DriftSqlType.double
                  ? 'REAL'
                  : type == DriftSqlType.blob
                  ? 'BLOB'
                  : 'INTEGER';
              final row = actual[entry.key]!;
              if (row.read<String>('type').toUpperCase() != expectedType ||
                  (row.read<int>('pk') > 0) !=
                      table.$primaryKey.contains(column)) {
                throw StateError(
                  'Unexpected definition of ${table.actualTableName}.${entry.key}.',
                );
              }
            }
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
          final integrity = await customSelect('PRAGMA integrity_check').get();
          final foreignKeys = await customSelect('PRAGMA foreign_key_check')
              .get();
          if (integrity.length != 1 ||
              integrity.single.data.values.single != 'ok' ||
              foreignKeys.isNotEmpty) {
            throw StateError('Database integrity or foreign key check failed.');
          }
          await customStatement('PRAGMA user_version = 3');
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
