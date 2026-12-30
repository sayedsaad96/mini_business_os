import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'products_table.dart';

@DataClassName('WarehouseEntry')
class Warehouses extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get code => text().nullable()();
  TextColumn get warehouseType =>
      text().withDefault(const Constant('general'))(); // general, raw_materials, wip, finished_goods, scrap
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('WarehouseStockLevelEntry')
class WarehouseStockLevels extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get productId => text().references(Products, #id)();
  Int64Column get currentQuantityValue =>
      int64().withDefault(Constant(BigInt.zero))();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('WarehouseTransferEntry')
class WarehouseTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get transferNumber => text()();
  TextColumn get fromWarehouseId => text().references(Warehouses, #id)();
  TextColumn get toWarehouseId => text().references(Warehouses, #id)();
  TextColumn get productId => text().references(Products, #id)();
  Int64Column get quantityValue => int64()();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  TextColumn get notes => text().nullable()();
  TextColumn get createdByUserId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
