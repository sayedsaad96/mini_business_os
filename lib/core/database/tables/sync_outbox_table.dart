import 'package:drift/drift.dart';

@DataClassName('SyncOutboxEntry')
class SyncOutbox extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().nullable()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // 'insert', 'update', 'delete'
  TextColumn get payload => text()(); // JSON payload
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get status => text().withDefault(const Constant('pending'))(); // 'pending', 'syncing', 'synced', 'failed'
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  /// Actor bound at enqueue time so a later revocation can identify the
  /// committed offline transactions that fall inside the revocation window.
  TextColumn get actorId => text().nullable()();
  /// Server `disabled_at` marker for events committed before the employee was
  /// disabled and not yet acknowledged. Marked, never erased.
  DateTimeColumn get revocationWindow => dateTime().nullable()();
  /// True when local clock/sequence evidence cannot prove the event was
  /// committed before the revocation; the owner must review it.
  BoolColumn get windowUncertain => boolean().withDefault(const Constant(false))();
  TextColumn get windowNote => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
