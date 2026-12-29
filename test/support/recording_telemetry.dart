import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/sync/domain/models/operator_control_models.dart';
import 'package:mini_business_os/features/sync/domain/services/operator_control_service.dart';

/// In-memory stand-in for the operator control plane. Records the milestones
/// and error reports it receives and serves whatever messages and flags the
/// test sets.
class RecordingTelemetry extends Fake implements OperatorControlService {
  final milestones = <({String name, Map<String, Object?> metadata})>[];
  final reportedErrors = <String>[];
  final _changes = StreamController<void>.broadcast();
  final dismissed = <String>[];
  final flags = <String, bool>{};
  List<OperatorMessage> messages = [];
  int refreshes = 0;

  /// Controls expiry, so a test can move past a message's end.
  DateTime Function() now = DateTime.now;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> refresh({
    required String merchantId,
    required String branchId,
  }) async {
    refreshes++;
  }

  @override
  Future<List<OperatorMessage>> activeMessages() async => [
    for (final message in messages)
      if (message.isActiveAt(now()) && !dismissed.contains(message.id)) message,
  ];

  @override
  Future<void> dismissMessage(String id) async {
    dismissed.add(id);
    _changes.add(null);
  }

  @override
  Future<bool> isEnabled(String key, {bool defaultValue = false}) async =>
      flags[key] ?? defaultValue;

  @override
  Future<void> reportError(
    Object error,
    StackTrace stackTrace, {
    String severity = 'medium',
  }) async {
    reportedErrors.add('$error');
  }

  @override
  void track(String eventName, [Map<String, Object?> metadata = const {}]) {
    milestones.add((name: eventName, metadata: metadata));
  }

  @override
  void trackPosting(String action) {
    milestones.add((name: 'posting:$action', metadata: const {}));
  }

  /// What the service does after messages or flags changed.
  void notify() => _changes.add(null);

  Future<void> dispose() => _changes.close();
}

OperatorMessage telemetryMessage(
  String id, {
  String title = 'تحديث مجدول',
  String body = 'سيتم التحديث الساعة 2 صباحاً',
  String severity = 'info',
  Duration lifetime = const Duration(hours: 2),
}) => OperatorMessage(
  id: id,
  title: title,
  body: body,
  severity: severity,
  expiresAt: DateTime.now().add(lifetime),
  targetScope: 'branch',
);
