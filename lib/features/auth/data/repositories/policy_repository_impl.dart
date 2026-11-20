import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';

class PolicyRepositoryImpl implements PolicyRepository {
  final AppDatabase _db;

  PolicyRepositoryImpl(this._db);

  @override
  Future<PolicyLimit> getPolicyForRole({
    required String merchantId,
    required UserRole role,
  }) async {
    final row = await (_db.select(_db.policyLimits)
          ..where((p) => p.merchantId.equals(merchantId) & p.role.equals(role.name)))
        .getSingleOrNull();

    if (row != null) {
      return _mapRowToPolicy(row);
    }
    return PolicyLimit.defaultsFor(merchantId: merchantId, role: role);
  }

  @override
  Future<void> savePolicy(PolicyLimit policy) async {
    final now = DateTime.now();
    await _db.into(_db.policyLimits).insertOnConflictUpdate(
          PolicyLimitsCompanion(
            id: Value(policy.id),
            merchantId: Value(policy.merchantId),
            role: Value(policy.role.name),
            maxDiscountPercent: Value(policy.maxDiscountPercent),
            maxRefundAmountCents: Value(policy.maxRefundAmount.minorUnits),
            maxExpenseAmountCents: Value(policy.maxExpenseAmount.minorUnits),
            maxShiftVarianceCents: Value(policy.maxShiftVariance.minorUnits),
            emergencyManagerCapPercent: Value(policy.emergencyManagerCapPercent),
            canEditPrice: Value(policy.canEditPrice),
            canCancelInvoice: Value(policy.canCancelInvoice),
            updatedAt: Value(now),
            revision: Value(const Uuid().v4()),
          ),
        );
  }

  @override
  Future<List<PolicyLimit>> getAllPolicies({required String merchantId}) async {
    final rows = await (_db.select(_db.policyLimits)..where((p) => p.merchantId.equals(merchantId))).get();
    final configuredRoles = rows.map((r) => UserRole.fromString(r.role)).toSet();

    final results = rows.map(_mapRowToPolicy).toList();

    // Ensure defaults exist for primary operational roles
    for (final role in [UserRole.cashier, UserRole.manager]) {
      if (!configuredRoles.contains(role)) {
        results.add(PolicyLimit.defaultsFor(merchantId: merchantId, role: role));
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
