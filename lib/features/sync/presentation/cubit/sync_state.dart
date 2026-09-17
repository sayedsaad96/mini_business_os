import 'package:equatable/equatable.dart';
import '../../domain/models/sync_result.dart';

enum SyncStatus {
  initial,
  syncing,
  success,
  error,
}

class SyncState extends Equatable {
  final SyncStatus status;
  final bool isOnline;
  final int pendingCount;
  final DateTime? lastSyncedAt;
  final String? lastError;
  final SyncSessionResult? lastSessionResult;

  const SyncState({
    this.status = SyncStatus.initial,
    this.isOnline = true,
    this.pendingCount = 0,
    this.lastSyncedAt,
    this.lastError,
    this.lastSessionResult,
  });

  bool get isSyncing => status == SyncStatus.syncing;
  bool get hasPendingEvents => pendingCount > 0;
  bool get hasError => status == SyncStatus.error || lastError != null;

  SyncState copyWith({
    SyncStatus? status,
    bool? isOnline,
    int? pendingCount,
    DateTime? lastSyncedAt,
    String? lastError,
    SyncSessionResult? lastSessionResult,
    bool clearLastError = false,
  }) {
    return SyncState(
      status: status ?? this.status,
      isOnline: isOnline ?? this.isOnline,
      pendingCount: pendingCount ?? this.pendingCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      lastSessionResult: lastSessionResult ?? this.lastSessionResult,
    );
  }

  @override
  List<Object?> get props => [
        status,
        isOnline,
        pendingCount,
        lastSyncedAt,
        lastError,
        lastSessionResult,
      ];
}
