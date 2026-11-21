import 'package:drift/drift.dart';

import 'products_table.dart';
import 'sales_table.dart';
import 'units_table.dart';

@DataClassName('SaleItemEntry')
class SaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()(); // snapshot
  TextColumn get productBarcode => text().nullable()(); // snapshot
  TextColumn get unitId => text().references(Units, #id)();
  TextColumn get unitName => text()(); // snapshot
  IntColumn get quantityValue => integer()(); // raw fixed-scale value
  Int64Column get issuedInventoryValue => int64().nullable()();
  IntColumn get quantityScale => integer()(); // e.g. 1 or 1000
  IntColumn get baseUnitMultiplier =>
      integer().withDefault(const Constant(1))(); // packaging factor
  IntColumn get unitPrice => integer()(); // minor units snapshot
  IntColumn get costPriceSnapshot =>
      integer().withDefault(const Constant(0))(); // minor units snapshot
  IntColumn get discountAmount =>
      integer().withDefault(const Constant(0))(); // minor units
  IntColumn get totalPrice =>
      integer()(); // minor units (quantity * unitPrice - discount)
  IntColumn get invoiceDiscountShare => integer().nullable()();
  IntColumn get lineTaxAmount => integer().nullable()();
  TextColumn get taxMode => text().nullable()();
  IntColumn get taxRateBasisPoints => integer().nullable()();
  IntColumn get unitNetPrice => integer().nullable()();
  IntColumn get unitGrossPrice => integer().nullable()();
  IntColumn get lineNetAmount => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
