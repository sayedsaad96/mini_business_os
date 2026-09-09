import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'customers_table.dart';
import 'devices_table.dart';
import 'merchants_table.dart';

@DataClassName('SaleEntry')
class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get deviceId => text().nullable().references(Devices, #id)();
  TextColumn get cashierId => text().nullable()();
  TextColumn get invoiceNumber => text()(); // e.g. "INV-0001"
  TextColumn get customerId => text().references(Customers, #id)();
  IntColumn get subtotal => integer()(); // minor units
  IntColumn get discountAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get taxAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get totalAmount => integer()(); // minor units (subtotal - discount + tax)
  IntColumn get paidAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get remainingAmount => integer().withDefault(const Constant(0))(); // minor units (total - paid)
  TextColumn get paymentStatus => text().withDefault(const Constant('paid'))(); // 'paid', 'partially_paid', 'unpaid'
  TextColumn get status => text().withDefault(const Constant('completed'))(); // 'completed', 'cancelled', 'refunded'
  TextColumn get cancellationReason => text().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
