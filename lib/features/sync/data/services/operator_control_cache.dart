import 'dart:convert';

import '../../../../core/database/app_database.dart';
import '../../domain/models/operator_control_models.dart';

/// Offline-safe store in `sync_meta` for the operator control plane: the
/// last-approved feature flags and unexpired operator messages of a branch,
/// the messages dismissed on this device, and the outgoing error reports and
/// telemetry events waiting for the server. No schema version bump needed.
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
      return [];
    }
  }

  /// The branch the device last synced with; reads before the first sync of
  /// a session use it to find the cached values.
  Future<void> saveScope(String branchId) => _put(_scopeKey, branchId);

  Future<String?> loadScope() => _get(_scopeKey);

  Future<Set<String>> dismissedMessageIds(String branchId) async =>
      (await _readList(_dismissedKey(branchId))).whereType<String>().toSet();

  Future<void> saveDismissedMessageIds(String branchId, Set<String> ids) =>
      _put(_dismissedKey(branchId), jsonEncode(ids.toList()));

  Future<List<SanitizedErrorReport>> loadErrorReports() async => [
    for (final entry in await _readList(_errorQueueKey))
      SanitizedErrorReport.fromJson(Map<String, dynamic>.from(entry)),
  ];

  Future<void> saveErrorReports(List<SanitizedErrorReport> reports) =>
      _put(_errorQueueKey, jsonEncode([for (final r in reports) r.toSanitizedJson()]));

  Future<List<TelemetryEvent>> loadTelemetryEvents() async => [
    for (final entry in await _readList(_telemetryQueueKey))
      TelemetryEvent.fromJson(Map<String, dynamic>.from(entry)),
  ];

  Future<void> saveTelemetryEvents(List<TelemetryEvent> events) => _put(
    _telemetryQueueKey,
    jsonEncode([for (final e in events) e.toSanitizedJson()]),
  );

  Future<List<dynamic>> _readList(String key) async {
    final raw = await _get(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  static const _scopeKey = 'control.branch_id';
  static const _errorQueueKey = 'control.error_queue';
  static const _telemetryQueueKey = 'control.telemetry_queue';

  static String _dismissedKey(String branchId) => 'control.dismissed.$branchId';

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
