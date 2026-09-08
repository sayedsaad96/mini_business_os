import 'package:drift/drift.dart';
import 'products_table.dart';
import 'units_table.dart';

@DataClassName('ProductUnitEntry')
class ProductUnits extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get unitId => text().references(Units, #id)();
  IntColumn get conversionFactor => integer()(); // e.g. 1 carton = 100 spools -> factor = 100
  TextColumn get barcode => text().nullable()();
  IntColumn get sellingPrice => integer().nullable()(); // minor units override
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
