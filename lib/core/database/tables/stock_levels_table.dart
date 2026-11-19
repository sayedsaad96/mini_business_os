import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'products_table.dart';

@DataClassName('StockLevelEntry')
class StockLevels extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get productId => text().references(Products, #id)();
  Int64Column get currentQuantityValue =>
      int64()(); // rawValue in base unit scale
  Int64Column get inventoryValue => int64().nullable()();
  BoolColumn get needsValuationReview =>
      boolean().withDefault(const Constant(false))();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  IntColumn get averageCost =>
      integer().withDefault(const Constant(0))(); // minor units MWA
  IntColumn get lastCost =>
      integer().withDefault(const Constant(0))(); // minor units
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
