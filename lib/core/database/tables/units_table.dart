import 'package:drift/drift.dart';

@DataClassName('UnitEntry')
class Units extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get name => text().withLength(min: 1, max: 50)();
  TextColumn get symbol => text().withLength(min: 1, max: 20)();
  IntColumn get scale => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
