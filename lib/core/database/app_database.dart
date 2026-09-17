import 'package:drift/drift.dart';
import 'connection/connection.dart' as impl;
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

@DriftDatabase(tables: [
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
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? impl.connect());

  AppDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(syncOutbox);
          }
        },
      );
}
