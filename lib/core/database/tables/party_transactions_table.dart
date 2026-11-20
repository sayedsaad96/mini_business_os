import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'money_accounts_table.dart';

@DataClassName('PartyTransactionEntry')
class PartyTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get partyType => text()(); // 'customer' or 'supplier'
  TextColumn get partyId => text()(); // Customer ID or Supplier ID
  TextColumn get transactionType => text()(); // 'opening_balance', 'invoice', 'payment_collection', 'payment_settlement', 'adjustment', 'return'
  IntColumn get amount => integer()(); // Minor units (always positive)
  TextColumn get direction => text()(); // 'debit' (مدين) or 'credit' (دائن)
  TextColumn get moneyAccountId =>
      text().nullable().references(MoneyAccounts, #id)();
  TextColumn get referenceId => text().nullable()();
  TextColumn get paymentRequestHash => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
