import 'dart:convert';
import 'package:equatable/equatable.dart';
import '../../../../core/database/app_database.dart';

enum SyncEventStatus {
  pending,
  syncing,
  synced,
  failed;

  static SyncEventStatus fromString(String value) {
    switch (value.toLowerCase()) {
      case 'syncing':
        return SyncEventStatus.syncing;
      case 'synced':
        return SyncEventStatus.synced;
      case 'failed':
        return SyncEventStatus.failed;
      case 'pending':
      default:
        return SyncEventStatus.pending;
    }
  }

  String toDbValue() => name;
}

class SyncEvent extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final String entityType;
  final String entityId;
  final String operation; // 'insert', 'update', 'delete'
  final Map<String, dynamic> payload;
  final int version;
  final SyncEventStatus status;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? syncedAt;

  /// Actor bound at enqueue time (for posting bundles this mirrors the
  /// authority actor id). Optional for legacy/local events.
  final String? actorId;

  /// Server revocation marker plus review flags for events committed before
  /// an employee was disabled and not yet acknowledged.
  final DateTime? revocationWindow;
  final bool windowUncertain;
  final String? windowNote;

  const SyncEvent({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    this.version = 1,
    this.status = SyncEventStatus.pending,
    this.retryCount = 0,
    this.lastError,
    required this.createdAt,
    this.syncedAt,
    this.actorId,
    this.revocationWindow,
    this.windowUncertain = false,
    this.windowNote,
  });

  factory SyncEvent.fromEntry(SyncOutboxEntry entry) {
    Map<String, dynamic> parsedPayload = {};
    try {
      parsedPayload = jsonDecode(entry.payload) as Map<String, dynamic>;
    } catch (_) {
      parsedPayload = {'raw': entry.payload};
    }

    return SyncEvent(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      entityType: entry.entityType,
      entityId: entry.entityId,
      operation: entry.operation,
      payload: parsedPayload,
      version: entry.version,
      status: SyncEventStatus.fromString(entry.status),
      retryCount: entry.retryCount,
      lastError: entry.lastError,
      createdAt: entry.createdAt,
      syncedAt: entry.syncedAt,
      actorId: entry.actorId,
      revocationWindow: entry.revocationWindow,
      windowUncertain: entry.windowUncertain,
      windowNote: entry.windowNote,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'merchant_id': merchantId,
      'branch_id': branchId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': payload,
      'version': version,
      'status': status.name,
      'retry_count': retryCount,
      'last_error': lastError,
      'created_at': createdAt.toIso8601String(),
      'synced_at': syncedAt?.toIso8601String(),
      'actor_id': actorId,
      'revocation_window': revocationWindow?.toIso8601String(),
      'window_uncertain': windowUncertain,
      'window_note': windowNote,
    };
  }

  factory SyncEvent.fromJson(Map<String, dynamic> json) {
    return SyncEvent(
      id: json['id'] as String,
      merchantId: json['merchant_id'] as String,
      branchId: json['branch_id'] as String?,
      entityType: json['entity_type'] as String,
      entityId: json['entity_id'] as String,
      operation: json['operation'] as String,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
      version: json['version'] as int? ?? 1,
      status: SyncEventStatus.fromString(json['status'] as String? ?? 'pending'),
      retryCount: json['retry_count'] as int? ?? 0,
      lastError: json['last_error'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      syncedAt: json['synced_at'] != null ? DateTime.parse(json['synced_at'] as String) : null,
      actorId: json['actor_id'] as String?,
      revocationWindow: json['revocation_window'] != null
          ? DateTime.parse(json['revocation_window'] as String)
          : null,
      windowUncertain: json['window_uncertain'] as bool? ?? false,
      windowNote: json['window_note'] as String?,
    );
  }

  SyncEvent copyWith({
    SyncEventStatus? status,
    int? retryCount,
    String? lastError,
    DateTime? syncedAt,
    DateTime? revocationWindow,
    bool? windowUncertain,
    String? windowNote,
  }) {
    return SyncEvent(
      id: id,
      merchantId: merchantId,
      branchId: branchId,
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: payload,
      version: version,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt,
      syncedAt: syncedAt ?? this.syncedAt,
      actorId: actorId,
      revocationWindow: revocationWindow ?? this.revocationWindow,
      windowUncertain: windowUncertain ?? this.windowUncertain,
      windowNote: windowNote ?? this.windowNote,
    );
  }

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        entityType,
        entityId,
        operation,
        payload,
        version,
        status,
        retryCount,
        lastError,
        createdAt,
        syncedAt,
        actorId,
        revocationWindow,
        windowUncertain,
        windowNote,
      ];
}
