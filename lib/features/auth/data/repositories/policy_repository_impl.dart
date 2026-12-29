import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/app_capability.dart';
import '../../domain/models/policy_input_validator.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import '../../domain/services/staff_access_authorizer.dart';

class PolicyRepositoryImpl implements PolicyRepository {
  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;

  PolicyRepositoryImpl(this._db, {this._authorizer});

  @override
  Future<PolicyLimit> getPolicyForRole({
    required String merchantId,
    required UserRole role,
  }) async {
    final row =
        await (_db.select(_db.policyLimits)..where(
              (p) => p.merchantId.equals(merchantId) & p.role.equals(role.name),
            ))
            .getSingleOrNull();

    if (row != null) {
      return _mapRowToPolicy(row);
    }
    return PolicyLimit.defaultsFor(merchantId: merchantId, role: role);
  }

  @override
  Future<PolicyLimit> getEffectivePolicyForUser({
    required String merchantId,
    required String userId,
    required UserRole role,
  }) async {
    final base = await getPolicyForRole(merchantId: merchantId, role: role);
    final override =
        await (_db.select(_db.staffPolicyOverrides)..where(
              (o) => o.merchantId.equals(merchantId) & o.userId.equals(userId),
            ))
            .getSingleOrNull();
    if (override == null) return base;
    return PolicyLimit(
      id: '${base.id}:override:${override.id}',
      merchantId: merchantId,
      role: role,
      maxDiscountPercent:
          override.maxDiscountPercent ?? base.maxDiscountPercent,
      maxRefundAmount: override.maxRefundAmountCents != null
          ? Money(override.maxRefundAmountCents!)
          : base.maxRefundAmount,
      maxExpenseAmount: override.maxExpenseAmountCents != null
          ? Money(override.maxExpenseAmountCents!)
          : base.maxExpenseAmount,
      maxShiftVariance: override.maxShiftVarianceCents != null
          ? Money(override.maxShiftVarianceCents!)
          : base.maxShiftVariance,
      emergencyManagerCapPercent:
          override.emergencyManagerCapPercent ??
          base.emergencyManagerCapPercent,
      canEditPrice: override.canEditPrice ?? base.canEditPrice,
      canCancelInvoice: override.canCancelInvoice ?? base.canCancelInvoice,
      updatedAt: override.updatedAt,
      revision: '${base.revision ?? 'base'}:ov-${override.policyVersion}',
    );
  }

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
  }) async {
    await _authorizer?.requireCapability(
      AppCapability.managePolicies,
      merchantId: merchantId,
    );
    validatePolicyOverride(
      maxDiscountPercent: maxDiscountPercent,
      maxRefundAmountCents: maxRefundAmountCents,
      maxExpenseAmountCents: maxExpenseAmountCents,
      maxShiftVarianceCents: maxShiftVarianceCents,
      emergencyManagerCapPercent: emergencyManagerCapPercent,
    );
    final targetUser = await (_db.select(_db.users)
          ..where(
            (u) => u.id.equals(userId) & u.merchantId.equals(merchantId),
          ))
        .getSingleOrNull();
    if (targetUser == null) {
      throw StateError(
        l10n(
          'الموظف المستهدف غير موجود في هذا النشاط.',
          'Target staff member does not exist in this business.',
        ),
      );
    }
    final existing =
        await (_db.select(_db.staffPolicyOverrides)..where(
              (o) => o.merchantId.equals(merchantId) & o.userId.equals(userId),
            ))
            .getSingleOrNull();
    final now = DateTime.now();
    await _db
        .into(_db.staffPolicyOverrides)
        .insertOnConflictUpdate(
          StaffPolicyOverridesCompanion(
            id: Value(existing?.id ?? const Uuid().v4()),
            merchantId: Value(merchantId),
            userId: Value(userId),
            maxDiscountPercent: Value(maxDiscountPercent),
            maxRefundAmountCents: Value(maxRefundAmountCents),
            maxExpenseAmountCents: Value(maxExpenseAmountCents),
            maxShiftVarianceCents: Value(maxShiftVarianceCents),
            emergencyManagerCapPercent: Value(emergencyManagerCapPercent),
            canEditPrice: Value(canEditPrice),
            canCancelInvoice: Value(canCancelInvoice),
            policyVersion: Value((existing?.policyVersion ?? 0) + 1),
            updatedAt: Value(now),
          ),
        );
  }

  @override
  Future<void> savePolicy(PolicyLimit policy) async {
    await _authorizer?.requireCapability(
      AppCapability.managePolicies,
      merchantId: policy.merchantId,
    );
    validatePolicyLimit(policy);
    final now = DateTime.now();
    await _db
        .into(_db.policyLimits)
        .insertOnConflictUpdate(
          PolicyLimitsCompanion(
            id: Value(policy.id),
            merchantId: Value(policy.merchantId),
            role: Value(policy.role.name),
            maxDiscountPercent: Value(policy.maxDiscountPercent),
            maxRefundAmountCents: Value(policy.maxRefundAmount.minorUnits),
            maxExpenseAmountCents: Value(policy.maxExpenseAmount.minorUnits),
            maxShiftVarianceCents: Value(policy.maxShiftVariance.minorUnits),
            emergencyManagerCapPercent: Value(
              policy.emergencyManagerCapPercent,
            ),
            canEditPrice: Value(policy.canEditPrice),
            canCancelInvoice: Value(policy.canCancelInvoice),
            updatedAt: Value(now),
            revision: Value(const Uuid().v4()),
          ),
        );
  }

  @override
  Future<void> savePolicies(List<PolicyLimit> policies) async {
    if (policies.isEmpty) return;
    if (policies.any((p) => p.merchantId != policies.first.merchantId)) {
      throw ArgumentError('All policies must belong to the same merchant');
    }
    await _authorizer?.requireCapability(
      AppCapability.managePolicies,
      merchantId: policies.first.merchantId,
    );
    for (final policy in policies) {
      validatePolicyLimit(policy);
    }
    await _db.transaction(() async {
      for (final policy in policies) {
        await savePolicy(policy);
      }
    });
  }

  @override
  Future<List<PolicyLimit>> getAllPolicies({required String merchantId}) async {
    final rows = await (_db.select(
      _db.policyLimits,
    )..where((p) => p.merchantId.equals(merchantId))).get();
    final configuredRoles = rows
        .map((r) => UserRole.fromString(r.role))
        .toSet();

    final results = rows.map(_mapRowToPolicy).toList();

    // Ensure defaults exist for primary operational roles
    for (final role in [UserRole.cashier, UserRole.manager]) {
      if (!configuredRoles.contains(role)) {
        results.add(
          PolicyLimit.defaultsFor(merchantId: merchantId, role: role),
        );
      }
    }
    return results;
  }

  PolicyLimit _mapRowToPolicy(PolicyLimitRow row) {
    return PolicyLimit(
      id: row.id,
      merchantId: row.merchantId,
      role: UserRole.fromString(row.role),
      maxDiscountPercent: row.maxDiscountPercent,
      maxRefundAmount: Money(row.maxRefundAmountCents),
      maxExpenseAmount: Money(row.maxExpenseAmountCents),
      maxShiftVariance: Money(row.maxShiftVarianceCents),
      emergencyManagerCapPercent: row.emergencyManagerCapPercent,
      canEditPrice: row.canEditPrice,
      canCancelInvoice: row.canCancelInvoice,
      updatedAt: row.updatedAt,
      revision: row.revision,
    );
  }
}
