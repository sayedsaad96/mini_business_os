import 'package:drift/drift.dart';
import '../../../../core/database/app_database.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../domain/models/branch_pulse_summary.dart';
import '../../domain/models/data_freshness.dart';
import '../../domain/models/decision_item.dart';
import '../../domain/models/owner_pulse_metrics.dart';
import '../../domain/repositories/owner_remote_repository.dart';

class OwnerRemoteRepositoryImpl implements OwnerRemoteRepository {
  final AppDatabase db;
  final StaffAuthService staffAuth;
  final SyncRepository syncRepo;

  AppDatabase get _db => db;
  StaffAuthService get _staffAuth => staffAuth;
  SyncRepository get _syncRepo => syncRepo;

  OwnerRemoteRepositoryImpl({
    required this.db,
    required this.staffAuth,
    required this.syncRepo,
  });

  @override
  Future<OwnerPulseMetrics> getPulseMetrics(String merchantId, {String? branchId}) async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);

    // 1. Sales Today
    var salesQuery = _db.select(_db.sales)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.equals('completed'))
      ..where((tbl) => tbl.createdAt.isBiggerOrEqualValue(startOfDay));

    if (branchId != null) {
      salesQuery = salesQuery..where((tbl) => tbl.branchId.equals(branchId));
    }

    final salesList = await salesQuery.get();
    final totalSalesToday = salesList.fold<int>(0, (sum, s) => sum + s.totalAmount);
    final salesCountToday = salesList.length;

    // 2. Receivables (Customers) & Payables (Suppliers)
    final customersList = await (_db.select(_db.customers)
          ..where((tbl) => tbl.merchantId.equals(merchantId)))
        .get();
    final totalReceivables = customersList.fold<int>(
      0,
      (sum, c) => c.currentBalance > 0 ? sum + c.currentBalance : sum,
    );

    final suppliersList = await (_db.select(_db.suppliers)
          ..where((tbl) => tbl.merchantId.equals(merchantId)))
        .get();
    final totalPayables = suppliersList.fold<int>(
      0,
      (sum, s) => s.currentBalance > 0 ? sum + s.currentBalance : sum,
    );

    // 3. Active Shifts & Cash in Drawers
    var shiftsQuery = _db.select(_db.cashShifts)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.equals('open'));

    if (branchId != null) {
      shiftsQuery = shiftsQuery..where((tbl) => tbl.branchId.equals(branchId));
    }

    final activeShifts = await shiftsQuery.get();
    int totalCashInDrawers = 0;
    for (final shift in activeShifts) {
      totalCashInDrawers += shift.openingCash;
    }

    // 4. Branch Summaries
    final allBranches = await (_db.select(_db.branches)
          ..where((tbl) => tbl.merchantId.equals(merchantId)))
        .get();

    final branchSummaries = <BranchPulseSummary>[];
    for (final b in allBranches) {
      final bSales = salesList.where((s) => s.branchId == b.id).toList();
      final bSalesTotal = bSales.fold<int>(0, (sum, s) => sum + s.totalAmount);

      final bShift = activeShifts.where((s) => s.branchId == b.id).firstOrNull;
      String? cashierName;
      if (bShift != null && bShift.userId != null) {
        final cashier = await (_db.select(_db.users)
              ..where((tbl) => tbl.id.equals(bShift.userId!)))
            .getSingleOrNull();
        cashierName = cashier?.name;
      }

      final pendingCountQuery = _db.selectOnly(_db.approvalRequests)
        ..addColumns([_db.approvalRequests.id.count()])
        ..where(_db.approvalRequests.merchantId.equals(merchantId))
        ..where(_db.approvalRequests.branchId.equals(b.id))
        ..where(_db.approvalRequests.status.equals('pending'));

      final pendingCountResult = await pendingCountQuery.getSingle();
      final pendingCount = pendingCountResult.read(_db.approvalRequests.id.count()) ?? 0;

      branchSummaries.add(BranchPulseSummary(
        branchId: b.id,
        branchName: b.name,
        salesToday: bSalesTotal,
        salesCountToday: bSales.length,
        activeCashierName: cashierName,
        hasActiveShift: bShift != null,
        pendingApprovalsCount: pendingCount,
        isOnline: true,
      ));
    }

    return OwnerPulseMetrics(
      totalSalesToday: totalSalesToday,
      salesCountToday: salesCountToday,
      totalCollectionsToday: totalSalesToday, // Completed cash flow
      totalExpensesToday: 0,
      totalReceivables: totalReceivables,
      totalPayables: totalPayables,
      totalCashInDrawers: totalCashInDrawers,
      branchSummaries: branchSummaries,
      freshness: DataFreshness.now(),
    );
  }

  @override
  Stream<OwnerPulseMetrics> watchPulseMetrics(String merchantId, {String? branchId}) {
    return _db.select(_db.sales).watch().asyncMap(
          (_) => getPulseMetrics(merchantId, branchId: branchId),
        );
  }

  @override
  Future<List<DecisionItem>> getPendingDecisions(String merchantId, {String? branchId}) async {
    var query = _db.select(_db.approvalRequests)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.equals('pending'))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]);

    if (branchId != null) {
      query = query..where((tbl) => tbl.branchId.equals(branchId));
    }

    final rows = await query.get();
    return _mapRowsToDecisions(merchantId, rows);
  }

  @override
  Stream<List<DecisionItem>> watchPendingDecisions(String merchantId, {String? branchId}) {
    var query = _db.select(_db.approvalRequests)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.equals('pending'))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]);

    if (branchId != null) {
      query = query..where((tbl) => tbl.branchId.equals(branchId));
    }

    return query.watch().asyncMap((rows) => _mapRowsToDecisions(merchantId, rows));
  }

  @override
  Future<List<DecisionItem>> getResolvedDecisions(String merchantId, {int limit = 30}) async {
    final query = _db.select(_db.approvalRequests)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.isIn(const ['approved', 'rejected']))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.resolvedAt)])
      ..limit(limit);

    final rows = await query.get();
    return _mapRowsToDecisions(merchantId, rows);
  }

  @override
  Future<void> approveDecision({
    required String merchantId,
    required String decisionId,
    required String approvedByUserId,
    String? note,
  }) async {
    final resolvedAt = DateTime.now();

    await _db.transaction(() async {
      final req = await (_db.select(_db.approvalRequests)..where((tbl) => tbl.id.equals(decisionId))).getSingle();

      await (_db.update(_db.approvalRequests)..where((tbl) => tbl.id.equals(decisionId))).write(
        ApprovalRequestsCompanion(
          status: const Value('approved'),
          approvedByUserId: Value(approvedByUserId),
          reason: Value(note),
          resolvedAt: Value(resolvedAt),
        ),
      );

      await _syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: req.branchId,
        entityType: 'approval_action',
        entityId: decisionId,
        operation: 'insert',
        payload: {
          'requestId': decisionId,
          'status': 'approved',
          'reviewerId': approvedByUserId,
          'note': note,
          'resolvedAt': resolvedAt.toIso8601String(),
        },
      );
    });
  }

  @override
  Future<void> rejectDecision({
    required String merchantId,
    required String decisionId,
    required String rejectedByUserId,
    required String reason,
  }) async {
    final resolvedAt = DateTime.now();

    await _db.transaction(() async {
      final req = await (_db.select(_db.approvalRequests)..where((tbl) => tbl.id.equals(decisionId))).getSingle();

      await (_db.update(_db.approvalRequests)..where((tbl) => tbl.id.equals(decisionId))).write(
        ApprovalRequestsCompanion(
          status: const Value('rejected'),
          approvedByUserId: Value(rejectedByUserId),
          reason: Value(reason),
          resolvedAt: Value(resolvedAt),
        ),
      );

      await _syncRepo.enqueueEvent(
        merchantId: merchantId,
        branchId: req.branchId,
        entityType: 'approval_action',
        entityId: decisionId,
        operation: 'insert',
        payload: {
          'requestId': decisionId,
          'status': 'rejected',
          'reviewerId': rejectedByUserId,
          'reason': reason,
          'resolvedAt': resolvedAt.toIso8601String(),
        },
      );
    });
  }

  @override
  Future<bool> verifyOwnerPin(String merchantId, String pin) async {
    final user = await _staffAuth.verifyOverridePin(
      merchantId: merchantId,
      pin: pin,
      minimumRole: UserRole.owner,
    );
    return user != null;
  }

  Future<List<DecisionItem>> _mapRowsToDecisions(
    String merchantId,
    List<ApprovalRequest> rows,
  ) async {
    final branches = await (_db.select(_db.branches)..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final branchMap = {for (final b in branches) b.id: b.name};

    final users = await (_db.select(_db.users)..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final userMap = {for (final u in users) u.id: u.name};

    return rows.map((r) {
      final category = _mapActionTypeToCategory(r.actionType);
      final requestedValueInt = int.tryParse(r.requestedValue) ?? 0;
      final policyLimitInt = int.tryParse(r.policyLimit) ?? 0;

      DecisionStatus status = DecisionStatus.pending;
      if (r.status == 'approved' || r.status == 'approvedLocally' || r.status == 'emergencyOverride') {
        status = DecisionStatus.approved;
      } else if (r.status == 'rejected') {
        status = DecisionStatus.rejected;
      }

      return DecisionItem(
        id: r.id,
        branchId: r.branchId,
        branchName: branchMap[r.branchId] ?? 'الفرع',
        requesterId: r.requestedByUserId,
        requesterName: userMap[r.requestedByUserId] ?? 'موظف',
        category: category,
        title: _buildDecisionTitle(category, r.targetEntityDescription),
        description: r.targetEntityDescription,
        requestedValue: requestedValueInt,
        thresholdLimit: policyLimitInt,
        createdAt: r.createdAt,
        status: status,
        resolutionNote: r.reason,
        resolvedBy: r.approvedByUserId != null ? userMap[r.approvedByUserId!] : null,
        resolvedAt: r.resolvedAt,
      );
    }).toList();
  }

  DecisionCategory _mapActionTypeToCategory(String actionType) {
    switch (actionType) {
      case 'discount':
        return DecisionCategory.discountOverride;
      case 'credit_limit':
        return DecisionCategory.creditLimitOverride;
      case 'expense':
        return DecisionCategory.largeExpense;
      case 'refund':
      case 'return':
        return DecisionCategory.unusualReturn;
      case 'shiftVariance':
        return DecisionCategory.shiftVariance;
      default:
        return DecisionCategory.discountOverride;
    }
  }

  String _buildDecisionTitle(DecisionCategory cat, String desc) {
    switch (cat) {
      case DecisionCategory.discountOverride:
        return 'طلب خصم إضافي';
      case DecisionCategory.creditLimitOverride:
        return 'تجاوز حد الائتمان';
      case DecisionCategory.largeExpense:
        return 'طلب صرف مصروف';
      case DecisionCategory.unusualReturn:
        return 'مرتجع استثنائي';
      case DecisionCategory.shiftVariance:
        return 'فرق إغلاق وردية';
    }
  }
}
