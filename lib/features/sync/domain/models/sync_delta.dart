import 'package:equatable/equatable.dart';

import 'sync_remote_update.dart';

/// One pulled batch of remote updates plus the server-issued read cursor.
///
/// The caller must persist [nextCursor] in the same transaction that applies
/// [updates]; losing it only re-delivers the same idempotent updates.
class SyncDelta extends Equatable {
  const SyncDelta({
    required this.updates,
    this.nextCursor,
  });

  final List<SyncRemoteUpdate> updates;

  /// Opaque token issued by the server. Null means the server has no further
  /// cursor for this scope and the next pull starts from the beginning.
  final String? nextCursor;

  @override
  List<Object?> get props => [updates, nextCursor];
}
