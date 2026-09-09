import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';

@DataClassName('ReturnEntry')
class Returns extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get returnNumber => text()(); // e.g. "RET-0001"
  TextColumn get returnType => text()(); // 'sale_return', 'purchase_return'
  TextColumn get sourceInvoiceId => text().nullable()(); // Sale ID or Purchase ID
  TextColumn get sourceInvoiceNumber => text().nullable()();
  TextColumn get partyId => text().nullable()(); // Customer ID or Supplier ID
  TextColumn get partyName => text().nullable()();
  IntColumn get subtotal => integer()(); // minor units
  IntColumn get taxAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get totalAmount => integer()(); // minor units
  TextColumn get refundMethod => text()(); // 'cash', 'customer_balance', 'bank', 'exchange'
  TextColumn get moneyAccountId => text().nullable().references(MoneyAccounts, #id)();
  TextColumn get condition => text().withDefault(const Constant('resaleable'))(); // 'resaleable', 'damaged', 'mixed'
  TextColumn get notes => text().nullable()();
  TextColumn get exchangeInvoiceId => text().nullable()(); // If part of an exchange
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
