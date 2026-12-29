import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/models/approval_log_entry.dart';
import '../../domain/repositories/approval_repository.dart';

class ApprovalRepositoryImpl implements ApprovalRepository {
  final AppDatabase _db;
  final Uuid _uuid;

  ApprovalRepositoryImpl(this._db, [Uuid? uuid]) : _uuid = uuid ?? const Uuid();

  @override
  Future<ApprovalLogEntry> recordApprovalLog({
    required String merchantId,
    required String branchId,
    required String requestedByUserId,
    String? approvedByUserId,
    required ApprovalActionType actionType,
    required String targetEntityId,
    required String targetEntityDescription,
    required String requestedValue,
    required String policyLimit,
    required String status,
    String? reason,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();

    // Fetch names if possible
    String? reqName;
    if (requestedByUserId.isNotEmpty) {
      final u = await (_db.select(
        _db.users,
      )..where((x) => x.id.equals(requestedByUserId))).getSingleOrNull();
      reqName = u?.name;
    }

    String? apprName;
    if (approvedByUserId != null && approvedByUserId.isNotEmpty) {
      final u = await (_db.select(
        _db.users,
      )..where((x) => x.id.equals(approvedByUserId))).getSingleOrNull();
      apprName = u?.name;
    }

    await _db
        .into(_db.approvalRequests)
        .insert(
          ApprovalRequestsCompanion.insert(
            id: id,
            merchantId: merchantId,
            branchId: branchId,
            requestedByUserId: requestedByUserId,
            approvedByUserId: Value(approvedByUserId),
            actionType: actionType.name,
            targetEntityId: targetEntityId,
            targetEntityDescription: targetEntityDescription,
            requestedValue: requestedValue,
            policyLimit: policyLimit,
            status: status,
            reason: Value(reason),
            createdAt: Value(now),
            resolvedAt: Value(now),
          ),
        );

    return ApprovalLogEntry(
      id: id,
      merchantId: merchantId,
      branchId: branchId,
      requestedByUserId: requestedByUserId,
      requestedByUserName: reqName,
      approvedByUserId: approvedByUserId,
      approvedByUserName: apprName,
      actionType: actionType,
      targetEntityId: targetEntityId,
      targetEntityDescription: targetEntityDescription,
      requestedValue: requestedValue,
      policyLimit: policyLimit,
      status: status,
      reason: reason,
      createdAt: now,
      resolvedAt: now,
    );
  }

  @override
  Future<List<ApprovalLogEntry>> getApprovalLogs({
    required String merchantId,
    String? branchId,
    ApprovalActionType? actionType,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final query = _db.select(_db.approvalRequests)
      ..where((a) {
        var pred = a.merchantId.equals(merchantId);
        if (branchId != null && branchId.isNotEmpty) {
          pred = pred & a.branchId.equals(branchId);
        }
        if (actionType != null) {
          pred = pred & a.actionType.equals(actionType.name);
        }
        if (fromDate != null) {
          pred = pred & a.createdAt.isBiggerOrEqualValue(fromDate);
        }
        if (toDate != null) {
          pred = pred & a.createdAt.isSmallerOrEqualValue(toDate);
        }
        return pred;
      })
      ..orderBy([
        (a) => OrderingTerm(expression: a.createdAt, mode: OrderingMode.desc),
      ]);

    final rows = await query.get();

    // Cache user names to avoid N+1 queries
    final userIds = <String>{};
    for (final r in rows) {
      userIds.add(r.requestedByUserId);
      if (r.approvedByUserId != null) userIds.add(r.approvedByUserId!);
    }

    final usersMap = <String, String>{};
    if (userIds.isNotEmpty) {
      final users = await (_db.select(
        _db.users,
      )..where((u) => u.id.isIn(userIds))).get();
      for (final u in users) {
        usersMap[u.id] = u.name;
      }
    }

    return rows.map((r) {
      return ApprovalLogEntry(
        id: r.id,
        merchantId: r.merchantId,
        branchId: r.branchId,
        requestedByUserId: r.requestedByUserId,
        requestedByUserName: usersMap[r.requestedByUserId],
        approvedByUserId: r.approvedByUserId,
        approvedByUserName: r.approvedByUserId != null
            ? usersMap[r.approvedByUserId!]
            : null,
        actionType: ApprovalActionType.fromString(r.actionType),
        targetEntityId: r.targetEntityId,
        targetEntityDescription: r.targetEntityDescription,
        requestedValue: r.requestedValue,
        policyLimit: r.policyLimit,
        status: r.status,
        reason: r.reason,
        createdAt: r.createdAt,
        resolvedAt: r.resolvedAt,
      );
    }).toList();
  }
}
