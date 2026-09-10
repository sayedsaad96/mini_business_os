import '../models/policy_limit.dart';
import '../models/user_role.dart';

abstract class PolicyRepository {
  Future<PolicyLimit> getPolicyForRole({
    required String merchantId,
    required UserRole role,
  });

  Future<void> savePolicy(PolicyLimit policy);

  Future<List<PolicyLimit>> getAllPolicies({required String merchantId});
}
