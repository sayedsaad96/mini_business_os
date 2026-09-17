import 'package:equatable/equatable.dart';

class SyncRemoteUpdate extends Equatable {
  final String id;
  final String entityType;
  final String entityId;
  final String action; // 'upsert', 'delete', 'approval', 'revocation'
  final Map<String, dynamic> data;
  final DateTime timestamp;

  const SyncRemoteUpdate({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.data,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'data': data,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory SyncRemoteUpdate.fromJson(Map<String, dynamic> json) {
    return SyncRemoteUpdate(
      id: json['id'] as String,
      entityType: json['entity_type'] as String,
      entityId: json['entity_id'] as String,
      action: json['action'] as String,
      data: Map<String, dynamic>.from(json['data'] as Map),
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }

  @override
  List<Object?> get props => [id, entityType, entityId, action, data, timestamp];
}
