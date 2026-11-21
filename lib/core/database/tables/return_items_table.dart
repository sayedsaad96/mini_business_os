import 'package:drift/drift.dart';

import 'products_table.dart';
import 'returns_table.dart';

@DataClassName('ReturnItemEntry')
class ReturnItems extends Table {
  TextColumn get id => text()();
  TextColumn get returnId => text().references(Returns, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  TextColumn get unitId => text().nullable()();
  TextColumn get unitName => text().nullable()();
  IntColumn get baseUnitMultiplier =>
      integer().withDefault(const Constant(1))();
  TextColumn get sourceInvoiceItemId => text().nullable()();
  IntColumn get quantityScale => integer().nullable()();
  Int64Column get allocatedInventoryValue => int64().nullable()();
  IntColumn get quantity => integer()(); // integer scale 1000
  IntColumn get unitCost =>
      integer()(); // minor units (historical or current cost)
  IntColumn get unitPrice =>
      integer()(); // minor units (selling/purchase price)
  IntColumn get totalAmount => integer()(); // minor units
  IntColumn get lineTaxAmount => integer().nullable()();
  TextColumn get condition => text().withDefault(
    const Constant('resaleable'),
  )(); // 'resaleable', 'damaged'

  @override
  Set<Column> get primaryKey => {id};
}
