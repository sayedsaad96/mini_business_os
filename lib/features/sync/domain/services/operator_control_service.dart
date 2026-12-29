import '../models/operator_control_models.dart';

/// The device side of the operator control plane: operator messages shown on
/// the terminal, feature flags that keep working offline, and outgoing error
/// reports and telemetry that wait for the server when it is away.
abstract class OperatorControlService {
  /// Re-reads messages and feature flags after a sync session and sends what
  /// the queues hold. A failed read keeps the last values; it never throws.
  Future<void> refresh({required String merchantId, required String branchId});

  /// Emits after messages or flags changed on this device.
  Stream<void> get changes;

  /// Messages for the last synced branch that neither expired nor were
  /// dismissed on this device.
  Future<List<OperatorMessage>> activeMessages();

  Future<void> dismissMessage(String id);

  /// Last approved value of a feature flag, read from the device when
  /// offline.
  Future<bool> isEnabled(String key, {bool defaultValue = false});

  /// Queues a scrubbed report of [error]; nothing personal leaves the device.
  Future<void> reportError(
    Object error,
    StackTrace stackTrace, {
    String severity = 'medium',
  });

  /// Queues one of the canonical milestone events. Anything else is dropped.
  void track(String eventName, [Map<String, Object?> metadata]);

  /// Milestone for a posted action; actions that are not milestones are
  /// ignored.
  void trackPosting(String action);
}
