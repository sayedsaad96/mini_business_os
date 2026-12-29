import '../../../../core/money/money.dart';
import 'user_role.dart';

class PolicyLimit {
  final String id;
  final String merchantId;
  final UserRole role;
  final int maxDiscountPercent;
  final Money maxRefundAmount;
  final Money maxExpenseAmount;
  final Money maxShiftVariance;
  final int emergencyManagerCapPercent;
  final bool canEditPrice;
  final bool canCancelInvoice;
  final DateTime? updatedAt;
  final String? revision;

  const PolicyLimit({
    required this.id,
    required this.merchantId,
    required this.role,
    required this.maxDiscountPercent,
    required this.maxRefundAmount,
    required this.maxExpenseAmount,
    required this.maxShiftVariance,
    this.emergencyManagerCapPercent = 0,
    this.canEditPrice = false,
    this.canCancelInvoice = false,
    this.updatedAt,
    this.revision,
  });

  factory PolicyLimit.defaultsFor({
    required String merchantId,
    required UserRole role,
  }) {
    switch (role) {
      case UserRole.owner:
        return PolicyLimit(
          id: 'default-owner-$merchantId',
          merchantId: merchantId,
          role: UserRole.owner,
          maxDiscountPercent: 100,
          maxRefundAmount: const Money(9999999900),
          maxExpenseAmount: const Money(9999999900),
          maxShiftVariance: const Money(9999999900),
          emergencyManagerCapPercent: 100,
          canEditPrice: true,
          canCancelInvoice: true,
        );
      case UserRole.manager:
        return PolicyLimit(
          id: 'default-manager-$merchantId',
          merchantId: merchantId,
          role: UserRole.manager,
          maxDiscountPercent: 10,
          maxRefundAmount: const Money(300000), // 3,000.00 EGP
          maxExpenseAmount: const Money(200000), // 2,000.00 EGP
          maxShiftVariance: const Money(50000), // 500.00 EGP
          emergencyManagerCapPercent: 12,
          canEditPrice: true,
          canCancelInvoice: true,
        );
      case UserRole.accountant:
        return PolicyLimit(
          id: 'default-accountant-$merchantId',
          merchantId: merchantId,
          role: UserRole.accountant,
          maxDiscountPercent: 0,
          maxRefundAmount: const Money(100000), // 1,000.00 EGP
          maxExpenseAmount: const Money(500000), // 5,000.00 EGP
          maxShiftVariance: const Money(0),
          emergencyManagerCapPercent: 0,
          canEditPrice: false,
          canCancelInvoice: false,
        );
      case UserRole.cashier:
      case UserRole.viewer:
        return PolicyLimit(
          id: 'default-cashier-$merchantId',
          merchantId: merchantId,
          role: UserRole.cashier,
          maxDiscountPercent: 5,
          maxRefundAmount: const Money(50000), // 500.00 EGP
          maxExpenseAmount: const Money(30000), // 300.00 EGP
          maxShiftVariance: const Money(10000), // 100.00 EGP
          emergencyManagerCapPercent: 0,
          canEditPrice: false,
          canCancelInvoice: false,
        );
    }
  }

  PolicyLimit copyWith({
    String? id,
    String? merchantId,
    UserRole? role,
    int? maxDiscountPercent,
    Money? maxRefundAmount,
    Money? maxExpenseAmount,
    Money? maxShiftVariance,
    int? emergencyManagerCapPercent,
    bool? canEditPrice,
    bool? canCancelInvoice,
    DateTime? updatedAt,
    String? revision,
  }) {
    return PolicyLimit(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      role: role ?? this.role,
      maxDiscountPercent: maxDiscountPercent ?? this.maxDiscountPercent,
      maxRefundAmount: maxRefundAmount ?? this.maxRefundAmount,
      maxExpenseAmount: maxExpenseAmount ?? this.maxExpenseAmount,
      maxShiftVariance: maxShiftVariance ?? this.maxShiftVariance,
      emergencyManagerCapPercent:
          emergencyManagerCapPercent ?? this.emergencyManagerCapPercent,
      canEditPrice: canEditPrice ?? this.canEditPrice,
      canCancelInvoice: canCancelInvoice ?? this.canCancelInvoice,
      updatedAt: updatedAt ?? this.updatedAt,
      revision: revision ?? this.revision,
    );
  }
}
