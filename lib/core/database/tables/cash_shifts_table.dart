import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'devices_table.dart';
import 'merchants_table.dart';
import 'users_table.dart';

@DataClassName('CashShiftEntry')
class CashShifts extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get userId => text().nullable().references(Users, #id)();
  TextColumn get deviceId => text().nullable().references(Devices, #id)();
  IntColumn get shiftNumber => integer()();
  DateTimeColumn get openedAt => dateTime()();
  IntColumn get openingCash => integer()(); // minor units
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get expectedCash => integer().nullable()(); // minor units
  IntColumn get actualCash => integer().nullable()(); // minor units
  IntColumn get variance => integer().nullable()(); // minor units (actual - expected)
  TextColumn get status => text().withDefault(const Constant('open'))(); // 'open', 'closed'
  TextColumn get closingNotes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
