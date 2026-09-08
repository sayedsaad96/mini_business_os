import 'package:drift/drift.dart';
import 'branches_table.dart';

@DataClassName('MoneyAccountEntry')
class MoneyAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get name => text()(); // e.g. "درج الكاشير الرئيسي", "فودافون كاش", "إنستاباي"
  TextColumn get type => text()(); // cash, bank, wallet, pos_terminal
  IntColumn get openingBalance => integer().withDefault(const Constant(0))(); // minor units
  IntColumn get currentBalance => integer().withDefault(const Constant(0))(); // minor units
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
