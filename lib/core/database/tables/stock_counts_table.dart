import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'products_table.dart';
import 'stock_movements_table.dart';

@DataClassName('StockCountEntry')
class StockCounts extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get openedByUserId => text()();
  TextColumn get status => text()();
  BoolColumn get blind => boolean().withDefault(const Constant(false))();
  TextColumn get reviewedByUserId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get closedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('StockCountItemEntry')
class StockCountItems extends Table {
  TextColumn get countId => text().references(StockCounts, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  Int64Column get snapshotQuantity => int64()();
  IntColumn get quantityScale => integer()();
  TextColumn get snapshotVersion => text()();
  Int64Column get countedQuantity => int64().nullable()();
  TextColumn get adjustmentMovementId =>
      text().nullable().references(StockMovements, #id)();
  @override
  Set<Column> get primaryKey => {countId, productId};
}

@DataClassName('StockCountLockEntry')
class StockCountLocks extends Table {
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get countId => text().references(StockCounts, #id)();
  @override
  Set<Column> get primaryKey => {merchantId, branchId, productId};
}
