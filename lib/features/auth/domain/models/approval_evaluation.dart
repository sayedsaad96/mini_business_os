import 'user_role.dart';

sealed class ApprovalEvaluationResult {
  const ApprovalEvaluationResult();
}

class ApprovalAllowed extends ApprovalEvaluationResult {
  final bool isEmergencyOverride;

  const ApprovalAllowed({this.isEmergencyOverride = false});
}

class ApprovalRequired extends ApprovalEvaluationResult {
  final UserRole requiredRole;
  final String policyLimitDescription;
  final String requestedValueDescription;
  final bool isEmergencyCapApplicable;

  const ApprovalRequired({
    required this.requiredRole,
    required this.policyLimitDescription,
    required this.requestedValueDescription,
    this.isEmergencyCapApplicable = false,
  });
}

class ApprovalBlocked extends ApprovalEvaluationResult {
  final String reason;

  const ApprovalBlocked({required this.reason});
}
