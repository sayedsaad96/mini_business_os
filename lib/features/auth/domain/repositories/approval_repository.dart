import '../models/approval_action.dart';
import '../models/approval_log_entry.dart';

abstract class ApprovalRepository {
  Future<ApprovalLogEntry> recordApprovalLog({
    required String merchantId,
    required String branchId,
    required String requestedByUserId,
    String? approvedByUserId,
    required ApprovalActionType actionType,
    required String targetEntityId,
    required String targetEntityDescription,
    required String requestedValue,
    required String policyLimit,
    required String status,
    String? reason,
  });

  Future<List<ApprovalLogEntry>> getApprovalLogs({
    required String merchantId,
    String? branchId,
    ApprovalActionType? actionType,
    DateTime? fromDate,
    DateTime? toDate,
  });
}
