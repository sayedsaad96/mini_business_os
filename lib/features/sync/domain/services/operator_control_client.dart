import '../models/operator_control_models.dart';

/// Optional capability: the operator control plane. Messages and feature
/// flags are read from the gateway, sanitized error reports and telemetry
/// events are written to it. Every call carries the device's own bearer
/// token, so the server decides the merchant and branch scope.
abstract interface class OperatorControlClient {
  bool get supportsOperatorMessages;
  bool get supportsErrorReporting;
  bool get supportsFeatureFlags;
  bool get supportsTelemetry;

  Future<List<OperatorMessage>> fetchOperatorMessages();
  Future<FeatureFlagSet> fetchFeatureFlags();
  Future<bool> submitSanitizedError(SanitizedErrorReport report);
  Future<bool> submitTelemetryEvent(TelemetryEvent event);
}
