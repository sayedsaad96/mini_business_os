import 'package:drift/drift.dart';

/// Device-local PIN failure state; intentionally excluded from backup and sync.
class StaffPinAttempts extends Table {
  TextColumn get scope => text()();
  IntColumn get failures => integer()();
  IntColumn get blockedUntilMillis => integer().nullable()();

  @override
  Set<Column> get primaryKey => {scope};
}
