import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_action.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_evaluation.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';

void main() {
  group('Roles & Approvals Domain Unit Tests', () {
    test('UserRole provides correct Arabic labels and authority hierarchy', () {
      expect(UserRole.owner.arabicName, 'مالك المنشأة');
      expect(UserRole.manager.arabicName, 'مدير الفرع');
      expect(UserRole.cashier.arabicName, 'كاشير / مبيعات');
      expect(UserRole.accountant.arabicName, 'محاسب');
      expect(UserRole.viewer.arabicName, 'مشاهد / مستثمر');

      expect(UserRole.owner.hasAuthorityOver(UserRole.manager), isTrue);
      expect(UserRole.owner.hasAuthorityOver(UserRole.cashier), isTrue);
      expect(UserRole.manager.hasAuthorityOver(UserRole.cashier), isTrue);
      expect(UserRole.manager.hasAuthorityOver(UserRole.owner), isFalse);
      expect(UserRole.cashier.hasAuthorityOver(UserRole.manager), isFalse);

      expect(UserRole.fromString('cashier'), UserRole.cashier);
      expect(UserRole.fromString('manager'), UserRole.manager);
      expect(UserRole.fromString('owner'), UserRole.owner);
    });

    test('PolicyLimit.defaultsFor assigns appropriate thresholds per role', () {
      final cashierPolicy = PolicyLimit.defaultsFor(
        merchantId: 'm-1',
        role: UserRole.cashier,
      );
      expect(cashierPolicy.maxDiscountPercent, 5);
      expect(cashierPolicy.maxRefundAmount, const Money(50000)); // 500.00 EGP
      expect(cashierPolicy.maxExpenseAmount, const Money(30000)); // 300.00 EGP
      expect(cashierPolicy.maxShiftVariance, const Money(10000)); // 100.00 EGP
      expect(cashierPolicy.canCancelInvoice, isFalse);
      expect(cashierPolicy.canEditPrice, isFalse);

      final managerPolicy = PolicyLimit.defaultsFor(
        merchantId: 'm-1',
        role: UserRole.manager,
      );
      expect(managerPolicy.maxDiscountPercent, 10);
      expect(managerPolicy.maxRefundAmount, const Money(300000)); // 3000.00 EGP
      expect(managerPolicy.emergencyManagerCapPercent, 12);
      expect(managerPolicy.canCancelInvoice, isTrue);

      final ownerPolicy = PolicyLimit.defaultsFor(
        merchantId: 'm-1',
        role: UserRole.owner,
      );
      expect(ownerPolicy.maxDiscountPercent, 100);
      expect(ownerPolicy.canCancelInvoice, isTrue);
      expect(ownerPolicy.canEditPrice, isTrue);
    });

    test('ApprovalAction formats value display correctly for percentage and currency', () {
      final discountAction = ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'فاتورة بيع INV-001',
        requestedPercent: 15,
      );
      expect(discountAction.formattedValue, 'خصم 15%');

      final refundAction = ApprovalAction(
        type: ApprovalActionType.refund,
        targetEntityId: 'ret-1',
        targetEntityDescription: 'مرتجع فاتورة INV-002',
        requestedAmount: const Money(75000), // 750.00 EGP
      );
      expect(refundAction.formattedValue, 'مبلغ 750.00 ج.م');
    });

    test('ApprovalEvaluationResult states represent Allowed, Required, and Blocked', () {
      const allowed = ApprovalAllowed();
      expect(allowed.isEmergencyOverride, isFalse);

      const emergencyAllowed = ApprovalAllowed(isEmergencyOverride: true);
      expect(emergencyAllowed.isEmergencyOverride, isTrue);

      const required = ApprovalRequired(
        requiredRole: UserRole.manager,
        policyLimitDescription: 'الحد الأقصى للكاشير: 5%',
        requestedValueDescription: 'الخصم المطلوب: 12%',
      );
      expect(required.requiredRole, UserRole.manager);

      const blocked = ApprovalBlocked(reason: 'العملية تتجاوز سقف الطوارئ المسموح به');
      expect(blocked.reason, contains('سقف الطوارئ'));
    });

    test('UserProfile reflects active status and branch assignment', () {
      final profile = UserProfile(
        id: 'u-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'سيد سعد',
        role: UserRole.owner,
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
      );

      expect(profile.isOwner, isTrue);
      expect(profile.isCashier, isFalse);
      expect(profile.isAllBranches, isFalse);

      final globalAdmin = UserProfile(
        id: 'u-2',
        merchantId: 'm-1',
        branchId: null,
        name: 'المحاسب العام',
        role: UserRole.accountant,
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
      );
      expect(globalAdmin.isAllBranches, isTrue);
    });
  });
}
