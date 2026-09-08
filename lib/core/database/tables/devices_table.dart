import 'package:drift/drift.dart';

class Devices extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get deviceName => text()();
  TextColumn get platform => text()(); // windows, android, ios, web
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get activatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
