import '../models/approval_action.dart';
import '../models/approval_evaluation.dart';
import '../models/user_profile.dart';

abstract class ApprovalService {
  Future<ApprovalEvaluationResult> evaluate({
    required UserProfile activeUser,
    required ApprovalAction action,
  });
}
