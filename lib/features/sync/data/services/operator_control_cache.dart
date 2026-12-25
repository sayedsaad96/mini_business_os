import 'dart:convert';

import '../../../../core/database/app_database.dart';
import '../../domain/models/operator_control_models.dart';

/// Offline-safe cache storing last-approved feature flags and unexpired
/// operator messages in `sync_meta` without requiring a schema version bump.
class OperatorControlCache {
  const OperatorControlCache(this._db);

  final AppDatabase _db;

  static String _flagsKey(String branchId) => 'control.feature_flags.$branchId';
  static String _messagesKey(String branchId) => 'control.messages.$branchId';

  Future<void> saveFeatureFlags(String branchId, FeatureFlagSet flags) =>
      _put(_flagsKey(branchId), jsonEncode(flags.toJson()));

  Future<FeatureFlagSet> loadFeatureFlags(String branchId) async {
    final raw = await _get(_flagsKey(branchId));
    if (raw == null || raw.isEmpty) return const FeatureFlagSet({});
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const FeatureFlagSet({});
      return FeatureFlagSet.fromJson(decoded);
    } catch (_) {
      return const FeatureFlagSet({});
    }
  }

  Future<void> saveMessages(String branchId, List<OperatorMessage> messages) =>
      _put(
        _messagesKey(branchId),
        jsonEncode([for (final m in messages) m.toJson()]),
      );

  Future<List<OperatorMessage>> loadActiveMessages(
    String branchId, {
    DateTime? now,
  }) async {
    final raw = await _get(_messagesKey(branchId));
    if (raw == null || raw.isEmpty) return const [];
    final reference = (now ?? DateTime.now()).toUtc();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => OperatorMessage.fromJson(Map<String, dynamic>.from(e)))
          .where((m) => m.isActiveAt(reference))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _put(String key, String value) async {
    await _db.into(_db.syncMeta).insertOnConflictUpdate(
          SyncMetaCompanion.insert(
            key: key,
            value: value,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<String?> _get(String key) async {
    final row = await (_db.select(_db.syncMeta)
          ..where((m) => m.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }
}
