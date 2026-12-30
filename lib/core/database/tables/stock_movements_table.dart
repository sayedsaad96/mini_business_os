import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'products_table.dart';

@DataClassName('StockMovementEntry')
class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get movementType => text()(); // opening, purchase, sale, sale_return, purchase_return, damage, loss, adjustment_in, adjustment_out, transfer
  Int64Column get quantityValue => int64()(); // Signed rawValue
  Int64Column get inventoryValueDelta => int64().nullable()();
  IntColumn get quantityScale => integer()();
  IntColumn get costPrice => integer()(); // minor units
  TextColumn get referenceType => text().nullable()(); // initial_stock, invoice, manual_adjustment, damage_report, stock_count
  TextColumn get referenceId => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get warehouseId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get createdByUserId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
