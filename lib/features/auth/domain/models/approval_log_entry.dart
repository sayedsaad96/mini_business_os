import 'approval_action.dart';

class ApprovalLogEntry {
  final String id;
  final String merchantId;
  final String branchId;
  final String requestedByUserId;
  final String? requestedByUserName;
  final String? approvedByUserId;
  final String? approvedByUserName;
  final ApprovalActionType actionType;
  final String targetEntityId;
  final String targetEntityDescription;
  final String requestedValue;
  final String policyLimit;
  final String status; // approvedLocally, emergencyOverride, rejected, pending
  final String? reason;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const ApprovalLogEntry({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.requestedByUserId,
    this.requestedByUserName,
    this.approvedByUserId,
    this.approvedByUserName,
    required this.actionType,
    required this.targetEntityId,
    required this.targetEntityDescription,
    required this.requestedValue,
    required this.policyLimit,
    required this.status,
    this.reason,
    required this.createdAt,
    this.resolvedAt,
  });

  bool get isApproved =>
      status == 'approvedLocally' || status == 'emergencyOverride';
  bool get isEmergency => status == 'emergencyOverride';
}
