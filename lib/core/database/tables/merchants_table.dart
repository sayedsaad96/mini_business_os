import 'package:drift/drift.dart';

class Merchants extends Table {
  TextColumn get id => text()();
  TextColumn get merchantCode => text()();
  TextColumn get businessName => text()();
  TextColumn get businessPreset => text()(); // garment_supplies, supermarket, clothing, general_trade
  TextColumn get currency => text().withDefault(const Constant('EGP'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get syncStatus => text().withDefault(const Constant('synced'))();

  @override
  Set<Column> get primaryKey => {id};
}
