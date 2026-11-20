import 'package:drift/drift.dart';

import 'payment_schedules_table.dart';

@DataClassName('PaymentScheduleItemEntry')
class PaymentScheduleItems extends Table {
  TextColumn get id => text()();
  TextColumn get scheduleId => text().references(PaymentSchedules, #id)();
  // Drift resolves the column reference into a SQL check expression.
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  DateTimeColumn get dueDate => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
