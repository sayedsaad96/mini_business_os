import '../models/decision_item.dart';
import '../models/owner_pulse_metrics.dart';

abstract class OwnerRemoteRepository {
  /// Fetches consolidated pulse metrics across all branches or for a specific branch.
  Future<OwnerPulseMetrics> getPulseMetrics(
    String merchantId, {
    String? branchId,
  });

  /// Real-time stream of pulse metrics reflecting database mutations.
  Stream<OwnerPulseMetrics> watchPulseMetrics(
    String merchantId, {
    String? branchId,
  });

  /// Fetches all unresolved decision items requiring owner action.
  Future<List<DecisionItem>> getPendingDecisions(
    String merchantId, {
    String? branchId,
  });

  /// Stream of pending decisions count and items for badges and live inbox.
  Stream<List<DecisionItem>> watchPendingDecisions(
    String merchantId, {
    String? branchId,
  });

  /// Fetches recently resolved decisions for audit and history tracking.
  Future<List<DecisionItem>> getResolvedDecisions(
    String merchantId, {
    String? branchId,
    int limit = 30,
  });

  /// Approves a decision, updates local audit records, and enqueues an atomic sync event.
  Future<void> approveDecision({
    required String merchantId,
    required String decisionId,
    String? pin,
    String? note,
  });

  /// Rejects a decision, records reason, and enqueues an atomic sync event.
  Future<void> rejectDecision({
    required String merchantId,
    required String decisionId,
    required String reason,
  });

  /// Creates an idempotent pending decision request bound to a transaction
  /// revision, payload hash, and policy version.
  Future<DecisionItem> createDecisionRequest({
    required String merchantId,
    required String branchId,
    required String actionType,
    required String targetEntityId,
    required String targetDescription,
    required int requestedValue,
    required int policyLimit,
    required String transactionId,
    int revisionNumber = 1,
    required String payloadHash,
    required String policyVersion,
    DateTime? expiresAt,
  });

  /// Consumes an approved decision exactly once when transaction, payload
  /// hash, policy version, and expiry all match. Never posts business rows.
  Future<void> consumeDecision({
    required String merchantId,
    required String branchId,
    required String decisionId,
    required String transactionId,
    required String payloadHash,
    required String policyVersion,
  });

  /// Whether this writer device can submit remote approval requests to the
  /// owner's cloud Decision Inbox right now.
  Future<bool> checkRemoteApprovalAvailable() async => false;
}
