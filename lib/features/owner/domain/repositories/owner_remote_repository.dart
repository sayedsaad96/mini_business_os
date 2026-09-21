import '../models/decision_item.dart';
import '../models/owner_pulse_metrics.dart';

abstract class OwnerRemoteRepository {
  /// Fetches consolidated pulse metrics across all branches or for a specific branch.
  Future<OwnerPulseMetrics> getPulseMetrics(String merchantId, {String? branchId});

  /// Real-time stream of pulse metrics reflecting database mutations.
  Stream<OwnerPulseMetrics> watchPulseMetrics(String merchantId, {String? branchId});

  /// Fetches all unresolved decision items requiring owner action.
  Future<List<DecisionItem>> getPendingDecisions(String merchantId, {String? branchId});

  /// Stream of pending decisions count and items for badges and live inbox.
  Stream<List<DecisionItem>> watchPendingDecisions(String merchantId, {String? branchId});

  /// Fetches recently resolved decisions for audit and history tracking.
  Future<List<DecisionItem>> getResolvedDecisions(String merchantId, {int limit = 30});

  /// Approves a decision, updates local audit records, and enqueues an atomic sync event.
  Future<void> approveDecision({
    required String merchantId,
    required String decisionId,
    required String approvedByUserId,
    String? note,
  });

  /// Rejects a decision, records reason, and enqueues an atomic sync event.
  Future<void> rejectDecision({
    required String merchantId,
    required String decisionId,
    required String rejectedByUserId,
    required String reason,
  });

  /// Verifies owner credential PIN for sensitive actions.
  Future<bool> verifyOwnerPin(String merchantId, String pin);
}
