import '../../../../core/money/money.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/models/approval_evaluation.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import '../../domain/services/approval_service.dart';

class ApprovalServiceImpl implements ApprovalService {
  final PolicyRepository _policyRepository;

  ApprovalServiceImpl({required PolicyRepository policyRepository})
      : _policyRepository = policyRepository;

  @override
  Future<ApprovalEvaluationResult> evaluate({
    required UserProfile activeUser,
    required ApprovalAction action,
  }) async {
    // Solo Operator Rule: Owner is NEVER restricted or prompted for approval
    if (activeUser.isOwner) {
      return const ApprovalAllowed();
    }

    final policy = await _policyRepository.getPolicyForRole(
      merchantId: activeUser.merchantId,
      role: activeUser.role,
    );

    switch (action.type) {
      case ApprovalActionType.discount:
        final percent = action.requestedPercent ?? 0;
        if (percent <= policy.maxDiscountPercent) {
          return const ApprovalAllowed();
        }

        final isEmergency = policy.emergencyManagerCapPercent > 0 &&
            percent <= policy.emergencyManagerCapPercent;

        if (activeUser.isCashier) {
          return ApprovalRequired(
            requiredRole: UserRole.manager,
            policyLimitDescription: 'سقف الخصم للكاشير: ${policy.maxDiscountPercent}%',
            requestedValueDescription: 'الخصم المطلوب: $percent%',
            isEmergencyCapApplicable: isEmergency,
          );
        } else {
          return ApprovalRequired(
            requiredRole: UserRole.owner,
            policyLimitDescription: 'سقف الخصم للمدير: ${policy.maxDiscountPercent}%',
            requestedValueDescription: 'الخصم المطلوب: $percent%',
          );
        }

      case ApprovalActionType.refund:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxRefundAmount) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier ? UserRole.manager : UserRole.owner,
          policyLimitDescription: 'سقف الرد النقدي: ${policy.maxRefundAmount.formatted}',
          requestedValueDescription: 'المبلغ المطلوب: ${amount.formatted}',
        );

      case ApprovalActionType.expense:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxExpenseAmount) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier ? UserRole.manager : UserRole.owner,
          policyLimitDescription: 'سقف المصروف: ${policy.maxExpenseAmount.formatted}',
          requestedValueDescription: 'المبلغ المطلوب: ${amount.formatted}',
        );

      case ApprovalActionType.shiftVariance:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxShiftVariance) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier ? UserRole.manager : UserRole.owner,
          policyLimitDescription: 'أقصى عجز مسموح: ${policy.maxShiftVariance.formatted}',
          requestedValueDescription: 'العجز الفعلي: ${amount.formatted}',
        );

      case ApprovalActionType.cancellation:
        if (policy.canCancelInvoice) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: UserRole.manager,
          policyLimitDescription: 'إلغاء الفواتير يتطلب موافقة المدير',
          requestedValueDescription: action.targetEntityDescription,
        );

      case ApprovalActionType.priceOverride:
      case ApprovalActionType.belowMinPrice:
        if (policy.canEditPrice) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: UserRole.manager,
          policyLimitDescription: 'تعديل السعر يتطلب موافقة المدير',
          requestedValueDescription: action.targetEntityDescription,
        );
    }
  }
}
