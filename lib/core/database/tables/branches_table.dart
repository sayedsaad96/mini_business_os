import 'package:drift/drift.dart';

import '../../time/business_time_zone.dart';

@DataClassName('Branch')
class Branches extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchCode => text()();
  TextColumn get name => text()();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get businessTimeZone =>
      text().withDefault(const Constant(BusinessTimeZone.defaultId))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
