import 'package:drift/drift.dart';
import 'branches_table.dart';

@DataClassName('CustomerEntry')
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get creditLimit => integer().nullable()(); // minor units (piastres)
  IntColumn get openingBalance => integer().withDefault(const Constant(0))(); // signed minor units (positive = debtor, negative = creditor)
  IntColumn get currentBalance => integer().withDefault(const Constant(0))(); // signed minor units
  BoolColumn get isWalkIn => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
