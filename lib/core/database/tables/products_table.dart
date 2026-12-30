import 'package:drift/drift.dart';

import 'categories_table.dart';
import 'units_table.dart';

@DataClassName('ProductEntry')
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get baseUnitId => text().references(Units, #id)();
  IntColumn get defaultSellingPrice => integer()(); // minor units
  IntColumn get purchaseCost => integer()(); // minor units
  IntColumn get minSellingPrice => integer().nullable()(); // minor units
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get isTaxable => boolean().withDefault(const Constant(true))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get itemType =>
      text().withDefault(const Constant('finished_good'))();
  BoolColumn get isSellable => boolean().withDefault(const Constant(true))();
  Int64Column get reorderLevelValue => int64().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
