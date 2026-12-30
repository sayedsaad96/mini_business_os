import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'expenses_table.dart';
import 'money_accounts_table.dart';
import 'products_table.dart';
import 'units_table.dart';
import 'warehouses_table.dart';

@DataClassName('BomEntry')
class BillOfMaterials extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get outputProductId => text().references(Products, #id)();
  TextColumn get outputUnitId => text().references(Units, #id)();
  Int64Column get outputQuantityValue => int64()();
  IntColumn get outputQuantityScale =>
      integer().withDefault(const Constant(1))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get name => text()();
  IntColumn get expectedWasteBps => integer().withDefault(const Constant(0))();
  IntColumn get standardOverheadMinor =>
      integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BomItemEntry')
class BomItems extends Table {
  TextColumn get id => text()();
  TextColumn get bomId => text().references(BillOfMaterials, #id)();
  TextColumn get materialProductId => text().references(Products, #id)();
  TextColumn get unitId => text().references(Units, #id)();
  Int64Column get quantityValue => int64()();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  IntColumn get wasteAllowanceBps => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProductionOrderEntry')
class ProductionOrders extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get orderNumber => text()();
  TextColumn get bomId => text().nullable().references(BillOfMaterials, #id)();
  TextColumn get outputProductId => text().references(Products, #id)();
  TextColumn get outputUnitId => text().references(Units, #id)();
  TextColumn get sourceWarehouseId =>
      text().nullable().references(Warehouses, #id)();
  TextColumn get targetWarehouseId =>
      text().nullable().references(Warehouses, #id)();
  Int64Column get plannedQuantityValue => int64()();
  IntColumn get plannedQuantityScale =>
      integer().withDefault(const Constant(1))();
  Int64Column get producedQuantityValue =>
      int64().withDefault(Constant(BigInt.zero))();
  IntColumn get producedQuantityScale =>
      integer().withDefault(const Constant(1))();
  Int64Column get scrapQuantityValue =>
      int64().withDefault(Constant(BigInt.zero))();
  IntColumn get scrapQuantityScale =>
      integer().withDefault(const Constant(1))();
  TextColumn get status =>
      text().withDefault(const Constant('draft'))(); // draft, in_progress, completed, cancelled
  IntColumn get materialCostMinor => integer().withDefault(const Constant(0))();
  IntColumn get overheadCostMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalCostMinor => integer().withDefault(const Constant(0))();
  IntColumn get unitCostMinor => integer().withDefault(const Constant(0))();
  TextColumn get batchCode => text().nullable()();
  DateTimeColumn get expiryDate => dateTime().nullable()();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdByUserId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProductionOrderMaterialEntry')
class ProductionOrderMaterials extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().references(ProductionOrders, #id)();
  TextColumn get materialProductId => text().references(Products, #id)();
  TextColumn get unitId => text().references(Units, #id)();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  Int64Column get plannedQuantityValue => int64()();
  IntColumn get plannedQuantityScale =>
      integer().withDefault(const Constant(1))();
  Int64Column get issuedQuantityValue =>
      int64().withDefault(Constant(BigInt.zero))();
  IntColumn get issuedQuantityScale =>
      integer().withDefault(const Constant(1))();
  Int64Column get returnedQuantityValue =>
      int64().withDefault(Constant(BigInt.zero))();
  IntColumn get returnedQuantityScale =>
      integer().withDefault(const Constant(1))();
  IntColumn get unitCostSnapshot => integer().withDefault(const Constant(0))();
  IntColumn get totalCostMinor => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProductionOrderCostEntry')
class ProductionOrderCosts extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().references(ProductionOrders, #id)();
  TextColumn get costType => text()();
  TextColumn get description => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get moneyAccountId =>
      text().nullable().references(MoneyAccounts, #id)();
  TextColumn get expenseId => text().nullable().references(Expenses, #id)();
  TextColumn get createdByUserId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
