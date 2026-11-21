import 'package:drift/drift.dart';
import 'products_table.dart';
import 'purchases_table.dart';
import 'units_table.dart';

@DataClassName('PurchaseItemEntry')
class PurchaseItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text().references(Purchases, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()(); // snapshot
  TextColumn get unitId => text().references(Units, #id)();
  TextColumn get unitName => text()(); // snapshot
  IntColumn get quantityValue => integer()(); // raw fixed-scale value
  IntColumn get quantityScale => integer()(); // e.g. 1 or 1000
  IntColumn get baseUnitMultiplier => integer().withDefault(const Constant(1))(); // packaging factor
  IntColumn get unitCost => integer()(); // minor units snapshot
  IntColumn get discountAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get totalCost => integer()(); // minor units (quantity * unitCost - discount)
  IntColumn get invoiceDiscountShare => integer().nullable()();
  IntColumn get lineTaxAmount => integer().nullable()();
  TextColumn get taxMode => text().nullable()();
  IntColumn get taxRateBasisPoints => integer().nullable()();
  IntColumn get unitNetPrice => integer().nullable()();
  IntColumn get unitGrossPrice => integer().nullable()();
  IntColumn get lineNetAmount => integer().nullable()();
  IntColumn get previousAverageCost => integer().withDefault(const Constant(0))(); // minor units snapshot
  IntColumn get newAverageCost => integer().withDefault(const Constant(0))(); // minor units snapshot
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
