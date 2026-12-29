import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/auth/data/services/approval_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_action.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_evaluation.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';

class MockPolicyRepository implements PolicyRepository {
  final Map<UserRole, PolicyLimit> policies = {};

  @override
  Future<PolicyLimit> getPolicyForRole({
    required String merchantId,
    required UserRole role,
  }) async {
    return policies[role] ?? PolicyLimit.defaultsFor(merchantId: merchantId, role: role);
  }

  @override
  Future<PolicyLimit> getEffectivePolicyForUser({
    required String merchantId,
    required String userId,
    required UserRole role,
  }) => getPolicyForRole(merchantId: merchantId, role: role);

  @override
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
  }) async {}

  @override
  Future<void> savePolicy(PolicyLimit policy) async {
    policies[policy.role] = policy;
  }

  @override
  Future<void> savePolicies(List<PolicyLimit> policies) async {
    for (final policy in policies) {
      await savePolicy(policy);
    }
  }

  @override
  Future<List<PolicyLimit>> getAllPolicies({required String merchantId}) async {
    return policies.values.toList();
  }
}

void main() {
  late MockPolicyRepository policyRepo;
  late ApprovalServiceImpl approvalService;

  final ownerUser = UserProfile(
    id: 'u-owner-1',
    merchantId: 'm-1',
    name: 'المالك',
    role: UserRole.owner,
    isActive: true,
    createdAt: DateTime(2026, 1, 1),
  );

  final cashierUser = UserProfile(
    id: 'u-cashier-1',
    merchantId: 'm-1',
    name: 'الكاشير أحمد',
    role: UserRole.cashier,
    isActive: true,
    createdAt: DateTime(2026, 1, 1),
  );

  setUp(() {
    policyRepo = MockPolicyRepository();
    approvalService = ApprovalServiceImpl(policyRepo);
  });

  group('ApprovalService Evaluation Logic Tests', () {
    test('Solo Operator Rule: Owner is ALWAYS allowed without prompting approval', () async {
      final highDiscountAction = ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'INV-001',
        requestedPercent: 50,
      );

      final result = await approvalService.evaluate(
        activeUser: ownerUser,
        action: highDiscountAction,
      );

      expect(result, isA<ApprovalAllowed>());
    });

    test('Cashier discount within limit is Allowed without approval', () async {
      final normalDiscountAction = ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'INV-001',
        requestedPercent: 4, // limit is 5%
      );

      final result = await approvalService.evaluate(
        activeUser: cashierUser,
        action: normalDiscountAction,
      );

      expect(result, isA<ApprovalAllowed>());
    });

    test('Cashier discount above limit Requires Manager approval', () async {
      final highDiscountAction = ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'INV-001',
        requestedPercent: 8, // limit is 5%
      );

      final result = await approvalService.evaluate(
        activeUser: cashierUser,
        action: highDiscountAction,
      );

      expect(result, isA<ApprovalRequired>());
      final req = result as ApprovalRequired;
      expect(req.requiredRole, UserRole.manager);
      expect(req.policyLimitDescription, contains('5%'));
      expect(req.requestedValueDescription, contains('8%'));
    });

    test('Cashier refund exceeding 500 EGP Requires Manager approval', () async {
      final refundAction = ApprovalAction(
        type: ApprovalActionType.refund,
        targetEntityId: 'ret-1',
        targetEntityDescription: 'RET-001',
        requestedAmount: const Money(70000), // 700.00 EGP
      );

      final result = await approvalService.evaluate(
        activeUser: cashierUser,
        action: refundAction,
      );

      expect(result, isA<ApprovalRequired>());
      final req = result as ApprovalRequired;
      expect(req.requiredRole, UserRole.manager);
      expect(req.policyLimitDescription, contains('500.00'));
    });

    test('Cashier invoice cancellation requires manager approval', () async {
      const cancelAction = ApprovalAction(
        type: ApprovalActionType.cancellation,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'فاتورة بيع INV-001',
      );

      final result = await approvalService.evaluate(
        activeUser: cashierUser,
        action: cancelAction,
      );

      expect(result, isA<ApprovalRequired>());
      final req = result as ApprovalRequired;
      expect(req.requiredRole, UserRole.manager);
    });
  });
}
