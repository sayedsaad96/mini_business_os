import 'package:drift/drift.dart';

/// Durable device-level metadata such as the trusted server sync reference
/// (`device_status`, `server_time`, `last_sync_at`, `last_sequence`,
/// `policy_version`) used for clock-rollback and uncertain-window checks.
@DataClassName('SyncMetaEntry')
class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}
