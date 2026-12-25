import 'package:drift/drift.dart';

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get role => text()(); // owner, manager, cashier, accountant, viewer
  TextColumn get pinHash => text()(); // Hashed PIN credential, never plaintext
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  /// Server-authoritative revocation/CAS timestamp. Null while never disabled.
  DateTimeColumn get disabledAt => dateTime().nullable()();
  /// Policy version the local session/overrides were resolved against.
  IntColumn get policyVersion => integer().withDefault(const Constant(1))();
  /// True when a temporary PIN was issued and must be rotated before operating.
  BoolColumn get mustChangePin => boolean().withDefault(const Constant(false))();
  DateTimeColumn get pinUpdatedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
