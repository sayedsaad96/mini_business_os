import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/models/approval_evaluation.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import '../../domain/services/approval_service.dart';

class ApprovalServiceImpl implements ApprovalService {
  final PolicyRepository _policyRepository;

  ApprovalServiceImpl(this._policyRepository);

  @override
  Future<ApprovalEvaluationResult> evaluate({
    required UserProfile activeUser,
    required ApprovalAction action,
  }) async {
    // Solo Operator Rule: Owner is NEVER restricted or prompted for approval
    if (activeUser.isOwner) {
      return const ApprovalAllowed();
    }

    final policy = await _policyRepository.getEffectivePolicyForUser(
      merchantId: activeUser.merchantId,
      userId: activeUser.id,
      role: activeUser.role,
    );

    switch (action.type) {
      case ApprovalActionType.discount:
        final percent = action.requestedPercent ?? 0;
        if (percent <= policy.maxDiscountPercent) {
          return const ApprovalAllowed();
        }

        final isEmergency =
            policy.emergencyManagerCapPercent > 0 &&
            percent <= policy.emergencyManagerCapPercent;

        if (activeUser.isCashier) {
          return ApprovalRequired(
            requiredRole: UserRole.manager,
            policyLimitDescription: l10n(
              'سقف الخصم للكاشير: ${policy.maxDiscountPercent}%',
              'Cashier discount cap: ${policy.maxDiscountPercent}%',
            ),
            requestedValueDescription: l10n(
              'الخصم المطلوب: $percent%',
              'Requested discount: $percent%',
            ),
            isEmergencyCapApplicable: isEmergency,
          );
        } else {
          return ApprovalRequired(
            requiredRole: UserRole.owner,
            policyLimitDescription: l10n(
              'سقف الخصم للمدير: ${policy.maxDiscountPercent}%',
              'Manager discount cap: ${policy.maxDiscountPercent}%',
            ),
            requestedValueDescription: l10n(
              'الخصم المطلوب: $percent%',
              'Requested discount: $percent%',
            ),
          );
        }

      case ApprovalActionType.refund:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxRefundAmount) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier
              ? UserRole.manager
              : UserRole.owner,
          policyLimitDescription: l10n(
            'سقف الرد النقدي: ${policy.maxRefundAmount.formatted}',
            'Refund cap: ${policy.maxRefundAmount.formatted}',
          ),
          requestedValueDescription: l10n(
            'المبلغ المطلوب: ${amount.formatted}',
            'Requested amount: ${amount.formatted}',
          ),
        );

      case ApprovalActionType.expense:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxExpenseAmount) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier
              ? UserRole.manager
              : UserRole.owner,
          policyLimitDescription: l10n(
            'سقف المصروف: ${policy.maxExpenseAmount.formatted}',
            'Expense cap: ${policy.maxExpenseAmount.formatted}',
          ),
          requestedValueDescription: l10n(
            'المبلغ المطلوب: ${amount.formatted}',
            'Requested amount: ${amount.formatted}',
          ),
        );

      case ApprovalActionType.shiftVariance:
        final amount = action.requestedAmount ?? const Money(0);
        if (amount <= policy.maxShiftVariance) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: activeUser.isCashier
              ? UserRole.manager
              : UserRole.owner,
          policyLimitDescription: l10n(
            'أقصى عجز مسموح: ${policy.maxShiftVariance.formatted}',
            'Max allowed variance: ${policy.maxShiftVariance.formatted}',
          ),
          requestedValueDescription: l10n(
            'العجز الفعلي: ${amount.formatted}',
            'Actual variance: ${amount.formatted}',
          ),
        );

      case ApprovalActionType.cancellation:
        if (policy.canCancelInvoice) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: UserRole.manager,
          policyLimitDescription: l10n(
            'إلغاء الفواتير يتطلب موافقة المدير',
            'Cancelling invoices requires manager approval',
          ),
          requestedValueDescription: action.targetEntityDescription,
        );

      case ApprovalActionType.priceOverride:
      case ApprovalActionType.belowMinPrice:
        if (policy.canEditPrice) {
          return const ApprovalAllowed();
        }
        return ApprovalRequired(
          requiredRole: UserRole.manager,
          policyLimitDescription: l10n(
            'تعديل السعر يتطلب موافقة المدير',
            'Price override requires manager approval',
          ),
          requestedValueDescription: action.targetEntityDescription,
        );
    }
  }
}
