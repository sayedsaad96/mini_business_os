import 'package:drift/drift.dart';
import 'connection/connection.dart' as impl;
import 'tables/merchants_table.dart';
import 'tables/branches_table.dart';
import 'tables/devices_table.dart';
import 'tables/users_table.dart';
import 'tables/audit_logs_table.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [
  Merchants,
  Branches,
  Devices,
  Users,
  AuditLogs,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? impl.connect());

  AppDatabase.forTesting(QueryExecutor connection) : super(connection);

  @override
  int get schemaVersion => 1;
}
