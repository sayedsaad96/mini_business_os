import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';

@DataClassName('ExpenseEntry')
class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get moneyAccountId => text().references(MoneyAccounts, #id)();
  TextColumn get categoryId => text()(); // rent, utilities, salaries, packaging, transport, maintenance, hospitality, government, other
  TextColumn get categoryName => text()(); // e.g. "إيجار المحل", "مرتبات ويوميات"
  IntColumn get amount => integer()(); // minor units
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))(); // cash, bank_transfer, wallet, card, other
  TextColumn get recipientName => text().nullable()();
  TextColumn get receiptNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get expenseDate => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
