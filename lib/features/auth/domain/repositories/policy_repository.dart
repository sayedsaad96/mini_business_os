import '../models/policy_limit.dart';
import '../models/user_role.dart';

abstract class PolicyRepository {
  Future<PolicyLimit> getPolicyForRole({
    required String merchantId,
    required UserRole role,
  });

  Future<PolicyLimit> getEffectivePolicyForUser({
    required String merchantId,
    required String userId,
    required UserRole role,
  });

  Future<void> saveStaffPolicyOverride({
    required String merchantId,
    required String userId,
    int? maxDiscountPercent,
    int? maxRefundAmountCents,
    int? maxExpenseAmountCents,
    int? maxShiftVarianceCents,
    int? emergencyManagerCapPercent,
    bool? canEditPrice,
    bool? canCancelInvoice,
  });

  Future<void> savePolicy(PolicyLimit policy);

  /// Saves the complete set as one transaction.
  Future<void> savePolicies(List<PolicyLimit> policies);

  Future<List<PolicyLimit>> getAllPolicies({required String merchantId});
}
