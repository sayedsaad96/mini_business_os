import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';
import 'sales_table.dart';

@DataClassName('PaymentEntry')
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get moneyAccountId => text().references(MoneyAccounts, #id)();
  IntColumn get amount => integer()(); // minor units (always positive)
  TextColumn get paymentMethod => text()(); // 'cash', 'card', 'wallet', 'instapay', 'bank_transfer', 'other'
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
