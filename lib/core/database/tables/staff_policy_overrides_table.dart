import 'package:drift/drift.dart';

/// Per-employee policy overrides layered over role defaults (`PolicyLimits`).
@DataClassName('StaffPolicyOverrideRow')
class StaffPolicyOverrides extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get userId => text()();
  IntColumn get maxDiscountPercent => integer().nullable()();
  IntColumn get maxRefundAmountCents => integer().nullable()();
  IntColumn get maxExpenseAmountCents => integer().nullable()();
  IntColumn get maxShiftVarianceCents => integer().nullable()();
  IntColumn get emergencyManagerCapPercent => integer().nullable()();
  BoolColumn get canEditPrice => boolean().nullable()();
  BoolColumn get canCancelInvoice => boolean().nullable()();
  IntColumn get policyVersion => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
