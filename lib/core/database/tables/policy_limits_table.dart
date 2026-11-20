import 'package:drift/drift.dart';

@DataClassName('PolicyLimitRow')
class PolicyLimits extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get role => text()(); // cashier, manager
  IntColumn get maxDiscountPercent => integer().withDefault(const Constant(0))();
  IntColumn get maxRefundAmountCents => integer().withDefault(const Constant(0))();
  IntColumn get maxExpenseAmountCents => integer().withDefault(const Constant(0))();
  IntColumn get maxShiftVarianceCents => integer().withDefault(const Constant(0))();
  IntColumn get emergencyManagerCapPercent => integer().withDefault(const Constant(0))();
  BoolColumn get canEditPrice => boolean().withDefault(const Constant(false))();
  BoolColumn get canCancelInvoice => boolean().withDefault(const Constant(false))();
  TextColumn get revision => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
