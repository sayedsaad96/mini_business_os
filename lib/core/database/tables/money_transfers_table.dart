import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';

@DataClassName('MoneyTransferEntry')
class MoneyTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  @ReferenceName('transfersOut')
  TextColumn get fromAccountId => text().references(MoneyAccounts, #id)();
  @ReferenceName('transfersIn')
  TextColumn get toAccountId => text().references(MoneyAccounts, #id)();
  IntColumn get amount => integer()(); // minor units (always positive)
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
