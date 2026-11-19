import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';

@DataClassName('MoneyAccountMovementEntry')
class MoneyAccountMovements extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get accountId => text().references(MoneyAccounts, #id)();
  TextColumn get transactionId => text()();
  TextColumn get kind => text()();
  IntColumn get signedAmount => integer()();
  TextColumn get currency => text()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get actorId => text().nullable()();
  TextColumn get sessionId => text().nullable()();
  TextColumn get deviceId => text().nullable()();
  DateTimeColumn get effectiveAt => dateTime()();
  DateTimeColumn get recordedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
