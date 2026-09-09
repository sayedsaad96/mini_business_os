import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'suppliers_table.dart';

@DataClassName('PurchaseEntry')
class Purchases extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get invoiceNumber => text()(); // e.g. "PUR-0001"
  TextColumn get supplierInvoiceNumber => text().nullable()(); // Supplier's physical invoice number
  TextColumn get supplierId => text().references(Suppliers, #id)();
  IntColumn get subtotal => integer()(); // minor units
  IntColumn get discountAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get taxAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get totalAmount => integer()(); // minor units (subtotal - discount + tax)
  IntColumn get paidAmount => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get remainingAmount => integer().withDefault(const Constant(0))(); // minor units (total - paid)
  TextColumn get paymentStatus => text().withDefault(const Constant('paid'))(); // 'paid', 'partially_paid', 'unpaid'
  TextColumn get paymentTerms => text().withDefault(const Constant('immediate'))(); // 'immediate', 'net_7', 'net_15', 'net_30', 'net_60', 'custom'
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('received'))(); // 'received', 'ordered', 'cancelled'
  TextColumn get cancellationReason => text().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
