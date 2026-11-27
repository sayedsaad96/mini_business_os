import 'package:drift/drift.dart';

/// Server-issued read cursors per sync scope, persisted only after a pulled
/// batch applies successfully. Losing a cursor re-delivers idempotent updates.
@DataClassName('SyncPullCursorEntry')
class SyncPullCursors extends Table {
  TextColumn get merchantId => text()();

  /// '' for the merchant-wide scope, or the branch ID.
  TextColumn get scopeKey => text()();

  TextColumn get cursorToken => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {merchantId, scopeKey};
}
