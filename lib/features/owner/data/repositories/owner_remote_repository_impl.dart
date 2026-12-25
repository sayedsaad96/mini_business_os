import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../reports/domain/models/daily_closing_summary.dart';
import '../../../reports/domain/repositories/report_repository.dart';
import '../../../shifts/data/repositories/shift_repository_impl.dart';
import '../../../shifts/domain/repositories/shift_repository.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../domain/models/branch_pulse_summary.dart';
import '../../domain/models/data_freshness.dart';
import '../../domain/models/decision_item.dart';
import '../../domain/models/owner_pulse_metrics.dart';
import '../../domain/repositories/owner_remote_repository.dart';
import '../../domain/services/owner_cloud_client.dart';

class OwnerRemoteRepositoryImpl implements OwnerRemoteRepository {
  final AppDatabase db;
  final StaffAuthService staffAuth;
  final SyncRepository syncRepo;
  final ReportRepository reports;
  final OwnerCloudClient? cloudClient;
  final ShiftRepository? shiftRepo;
  static const _uuid = Uuid();
  static const _staleThreshold = Duration(minutes: 15);

  AppDatabase get _db => db;
  StaffAuthService get _staffAuth => staffAuth;
  SyncRepository get _syncRepo => syncRepo;

  OwnerRemoteRepositoryImpl({
    required this.db,
    required this.staffAuth,
    required this.syncRepo,
    required this.reports,
    this.cloudClient,
    this.shiftRepo,
  });

  @override
  Future<OwnerPulseMetrics> getPulseMetrics(
    String merchantId, {
    String? branchId,
  }) async {
    OwnerCloudPulse? cloudPulse;
    final cloud = cloudClient;
    if (cloud != null && cloud.supportsOwnerPulse) {
      try {
        cloudPulse = await cloud.fetchOwnerPulse(branchId: branchId);
      } catch (_) {
        cloudPulse = null;
      }
    }
    return _db.transaction(() async {
      final now = DateTime.now();
      final shiftsCalculator = shiftRepo ?? ShiftRepositoryImpl.forTesting(_db);
      final branches =
          await (_db.select(_db.branches)
                ..where((row) => row.merchantId.equals(merchantId))
                ..orderBy([(row) => OrderingTerm.asc(row.name)]))
              .get();
      final shifts =
          await (_db.select(_db.cashShifts)
                ..where(
                  (row) =>
                      row.merchantId.equals(merchantId) &
                      row.status.equals('open'),
                )
                ..orderBy([(row) => OrderingTerm.desc(row.openedAt)]))
              .get();
      final expectedByShiftId = <String, int>{};
      for (final shift in shifts) {
        final summary = await shiftsCalculator.calculateShiftSummary(shift.id);
        expectedByShiftId[shift.id] = summary.expectedCash.minorUnits;
      }
      final cloudByBranch = {
        for (final entry in cloudPulse?.branches ?? const <OwnerCloudBranchFreshness>[])
          entry.branchId: entry,
      };
      final daily = <DailyClosingSummary>[];
      final branchSummaries = <BranchPulseSummary>[];
      for (final branch in branches) {
        final summary = await reports.getDailyClosingSummary(
          merchantId: merchantId,
          branchId: branch.id,
          date: BusinessTimeZone.dateAt(now, branch.businessTimeZone),
        );
        if (branchId == null || branch.id == branchId) daily.add(summary);
        final branchShift = shifts
            .where((shift) => shift.branchId == branch.id)
            .firstOrNull;
        final drawerCash = shifts
            .where((shift) => shift.branchId == branch.id)
            .fold(0, (sum, shift) => sum + (expectedByShiftId[shift.id] ?? shift.openingCash));
        branchSummaries.add(
          await _branchPulse(
            branch,
            summary,
            branchShift,
            expectedDrawerCash: drawerCash,
            cloudBranch: cloudByBranch[branch.id],
            cloudConfigured: cloud != null,
          ),
        );
      }
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchantId,
        branchId: branchId,
      );
      final includedBranches = branchId == null
          ? branchSummaries
          : branchSummaries.where((b) => b.branchId == branchId).toList();
      final overallFreshness = _aggregateFreshness(
        includedBranches,
        cloudConfigured: cloud != null,
        cloudLoaded: cloudPulse != null,
      );

      return OwnerPulseMetrics(
        totalSalesToday: daily.fold(
          0,
          (sum, day) => sum + day.netSales.minorUnits,
        ),
        salesCountToday: daily.fold(0, (sum, day) => sum + day.salesCount),
        totalCollectionsToday: daily.fold(
          0,
          (sum, day) => sum + day.netCollections.minorUnits,
        ),
        totalExpensesToday: daily.fold(
          0,
          (sum, day) => sum + day.totalExpenses.minorUnits,
        ),
        totalReceivables: debts.totalCustomerReceivables.minorUnits,
        totalPayables: debts.totalSupplierPayables.minorUnits,
        totalCashInDrawers: shifts
            .where((shift) => branchId == null || shift.branchId == branchId)
            .fold(
              0,
              (sum, shift) =>
                  sum + (expectedByShiftId[shift.id] ?? shift.openingCash),
            ),
        branchSummaries: branchSummaries,
        freshness: overallFreshness,
      );
    });
  }

  DataFreshness _aggregateFreshness(
    List<BranchPulseSummary> branches, {
    required bool cloudConfigured,
    required bool cloudLoaded,
  }) {
    if (!cloudConfigured) return const DataFreshness.local();
    if (!cloudLoaded || branches.isEmpty) return DataFreshness.offline();
    final staleCount = branches.where((b) => b.isStale).length;
    final incompleteCount = branches.where((b) => b.isIncomplete).length;
    final ackDates = branches.map((b) => b.lastSyncAt).nonNulls.toList()
      ..sort();
    final oldestAck = ackDates.isEmpty ? null : ackDates.first;
    if (incompleteCount > 0) {
      return DataFreshness.incomplete(
        lastSyncedAt: oldestAck,
        incompleteBranchCount: incompleteCount,
        staleBranchCount: staleCount,
      );
    }
    if (staleCount > 0) {
      return DataFreshness.stale(
        lastSyncedAt: oldestAck,
        staleBranchCount: staleCount,
      );
    }
    return DataFreshness(
      lastSyncedAt: oldestAck,
      isOnline: true,
      state: DataFreshnessState.live,
    );
  }

  Future<BranchPulseSummary> _branchPulse(
    Branch branch,
    DailyClosingSummary summary,
    CashShiftEntry? shift, {
    required int expectedDrawerCash,
    OwnerCloudBranchFreshness? cloudBranch,
    required bool cloudConfigured,
  }) async {
    final cashierId = shift?.userId;
    final cashier = cashierId == null
        ? null
        : await (_db.select(_db.users)..where(
                (row) =>
                    row.id.equals(cashierId) &
                    row.merchantId.equals(branch.merchantId) &
                    row.branchId.equals(branch.id),
              ))
              .getSingleOrNull();
    final requests = _db.approvalRequests;
    final count = requests.id.count();
    final pending =
        await (_db.selectOnly(requests)
              ..addColumns([count])
              ..where(
                requests.merchantId.equals(branch.merchantId) &
                    requests.branchId.equals(branch.id) &
                    requests.status.equals('pending'),
              ))
            .getSingle();

    final DataFreshness freshness;
    final bool isOnline;
    final bool isLocalOnly;
    final DateTime? lastSyncAt;
    if (cloudBranch != null) {
      lastSyncAt = cloudBranch.lastAckAt;
      isLocalOnly = false;
      isOnline = true;
      if (cloudBranch.lastAckAt == null || cloudBranch.lastSequence <= 0) {
        freshness = DataFreshness.incomplete(lastSyncedAt: cloudBranch.lastAckAt);
      } else if (cloudBranch.serverTime.difference(cloudBranch.lastAckAt!) >=
          _staleThreshold) {
        freshness = DataFreshness.stale(lastSyncedAt: cloudBranch.lastAckAt);
      } else {
        freshness = DataFreshness(
          lastSyncedAt: cloudBranch.lastAckAt,
          isOnline: true,
          state: DataFreshnessState.live,
        );
      }
    } else if (cloudConfigured) {
      lastSyncAt = null;
      isLocalOnly = false;
      isOnline = false;
      freshness = DataFreshness.offline();
    } else {
      lastSyncAt = null;
      isLocalOnly = true;
      isOnline = false;
      freshness = const DataFreshness.local();
    }

    return BranchPulseSummary(
      branchId: branch.id,
      branchName: branch.name,
      salesToday: summary.netSales.minorUnits,
      salesCountToday: summary.salesCount,
      expectedDrawerCash: expectedDrawerCash,
      businessTimeZone: branch.businessTimeZone,
      activeCashierName: cashier?.name,
      hasActiveShift: shift != null,
      pendingApprovalsCount:
          cloudBranch?.pendingApprovalsCount ?? (pending.read(count) ?? 0),
      lastSyncAt: lastSyncAt,
      isOnline: isOnline,
      isLocalOnly: isLocalOnly,
      freshness: freshness,
    );
  }

  @override
  Stream<OwnerPulseMetrics> watchPulseMetrics(
    String merchantId, {
    String? branchId,
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            _db.merchants,
            _db.branches,
            _db.sales,
            _db.returns,
            _db.invoiceRevisions,
            _db.expenses,
            _db.moneyAccountMovements,
            _db.paymentCheques,
            _db.customers,
            _db.suppliers,
            _db.cashShifts,
            _db.users,
            _db.approvalRequests,
          },
        )
        .watch()
        .asyncMap((_) => getPulseMetrics(merchantId, branchId: branchId));
  }

  @override
  Future<List<DecisionItem>> getPendingDecisions(
    String merchantId, {
    String? branchId,
  }) async {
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
  Stream<List<DecisionItem>> watchPendingDecisions(
    String merchantId, {
    String? branchId,
  }) {
    var query = _db.select(_db.approvalRequests)
      ..where((tbl) => tbl.merchantId.equals(merchantId))
      ..where((tbl) => tbl.status.equals('pending'))
      ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]);

    if (branchId != null) {
      query = query..where((tbl) => tbl.branchId.equals(branchId));
    }

    return query.watch().asyncMap(
      (rows) => _mapRowsToDecisions(merchantId, rows),
    );
  }

  @override
  Future<List<DecisionItem>> getResolvedDecisions(
    String merchantId, {
    String? branchId,
    int limit = 30,
  }) async {
    final query = _db.select(_db.approvalRequests)
      ..where((row) => row.merchantId.equals(merchantId))
      ..where(
        (row) => row.status.isIn(const [
          'approved',
          'approvedLocally',
          'emergencyOverride',
          'rejected',
          'expired',
          'cancelled',
          'consumed',
        ]),
      )
      ..orderBy([(row) => OrderingTerm.desc(row.resolvedAt)])
      ..limit(limit);
    if (branchId != null) query.where((row) => row.branchId.equals(branchId));

    return _mapRowsToDecisions(merchantId, await query.get());
  }

  @override
  Future<void> approveDecision({
    required String merchantId,
    required String decisionId,
    String? pin,
    String? note,
  }) async {
    final session = _ownerSession(merchantId);
    final request = await _loadPendingDecision(session, decisionId);
    final amount = int.tryParse(request.requestedValue);
    final needsPin =
        amount == null ||
        DecisionItem.requiresOwnerPin(
          _mapActionTypeToCategory(request.actionType),
          amount,
        );
    if (needsPin) {
      if (pin == null || pin.isEmpty) {
        throw StateError('يتطلب هذا الإجراء إدخال رمز PIN المالك');
      }
      // Failed PIN attempts must survive an unsuccessful decision transaction.
      final reviewer = await _staffAuth.verifyOverridePin(
        merchantId: merchantId,
        pin: pin,
        minimumRole: UserRole.owner,
      );
      if (reviewer?.id != session.userId) {
        throw StateError('رمز PIN غير صحيح، تعذر إتمام الموافقة');
      }
    }
    await _recordDecision(
      session,
      request,
      DecisionStatus.approved,
      note?.trim(),
    );
  }

  @override
  Future<void> rejectDecision({
    required String merchantId,
    required String decisionId,
    required String reason,
  }) async {
    final note = reason.trim();
    if (note.isEmpty) throw StateError('اذكر سبب رفض الطلب');
    final session = _ownerSession(merchantId);
    await _recordDecision(
      session,
      await _loadPendingDecision(session, decisionId),
      DecisionStatus.rejected,
      note,
    );
  }

  StaffSession _ownerSession(String merchantId) {
    final session = _staffAuth.activeSession;
    if (session == null ||
        session.merchantId != merchantId ||
        _staffAuth.activeUser?.role != UserRole.owner) {
      throw StateError('يلزم تسجيل الدخول بحساب مالك الفرع');
    }
    return session;
  }

  Expression<bool> _pendingDecision(
    $ApprovalRequestsTable row,
    StaffSession session,
    String id,
  ) =>
      row.id.equals(id) &
      row.merchantId.equals(session.merchantId) &
      row.branchId.equals(session.branchId) &
      row.status.equals('pending');

  Future<ApprovalRequest> _loadPendingDecision(
    StaffSession session,
    String id,
  ) async {
    final request = await (_db.select(
      _db.approvalRequests,
    )..where((row) => _pendingDecision(row, session, id))).getSingleOrNull();
    if (request == null) throw StateError('الطلب غير متاح في هذا الفرع');
    return request;
  }

  Future<void> _verifyOwnerScope(StaffSession session) async {
    final owners = _db.users;
    final branches = _db.branches;
    final devices = _db.devices;
    final scope =
        await (_db.select(owners).join([
              innerJoin(
                branches,
                branches.id.equalsExp(owners.branchId) &
                    branches.merchantId.equalsExp(owners.merchantId),
              ),
              innerJoin(
                devices,
                devices.branchId.equalsExp(branches.id) &
                    devices.merchantId.equalsExp(branches.merchantId),
              ),
            ])..where(
              owners.id.equals(session.userId) &
                  owners.merchantId.equals(session.merchantId) &
                  owners.role.equals(UserRole.owner.name) &
                  owners.isActive.equals(true) &
                  branches.id.equals(session.branchId) &
                  branches.status.equals('active') &
                  devices.id.equals(session.deviceId) &
                  devices.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (scope == null || _staffAuth.activeSession != session) {
      throw StateError('تغيّرت صلاحية جلسة المالك');
    }
  }

  @override
  Future<DecisionItem> createDecisionRequest({
    required String merchantId,
    required String branchId,
    required String actionType,
    required String targetEntityId,
    required String targetDescription,
    required int requestedValue,
    required int policyLimit,
    required String transactionId,
    int revisionNumber = 1,
    required String payloadHash,
    required String policyVersion,
    DateTime? expiresAt,
  }) async {
    final session = _staffAuth.activeSession;
    if (session == null ||
        session.merchantId != merchantId ||
        session.branchId != branchId) {
      throw StateError('يلزم تسجيل الدخول بحساب الفرع لإنشاء طلب موافقة');
    }
    final existing = await (_db.select(_db.approvalRequests)
          ..where(
            (row) =>
                row.merchantId.equals(merchantId) &
                row.branchId.equals(branchId) &
                row.transactionId.equals(transactionId) &
                row.payloadHash.equals(payloadHash) &
                row.status.equals('pending'),
          )
          ..limit(1))
        .getSingleOrNull();
    if (existing != null) {
      return (await _mapRowsToDecisions(merchantId, [existing])).single;
    }

    String id = _uuid.v4();
    final cloud = cloudClient;
    if (cloud != null && cloud.supportsOwnerDecisions) {
      final created = await cloud.createDecisionRequest(
        requestedBy: session.userId,
        actionType: actionType,
        targetEntityId: targetEntityId,
        targetDescription: targetDescription,
        requestedValue: requestedValue,
        policyLimit: policyLimit,
        transactionId: transactionId,
        revisionNumber: revisionNumber,
        payloadHash: payloadHash,
        policyVersion: policyVersion,
        expiresAt: expiresAt,
      );
      final serverId = created['id'];
      if (serverId is String && serverId.isNotEmpty) id = serverId;
    }

    final now = DateTime.now();
    await _db.into(_db.approvalRequests).insertOnConflictUpdate(
          ApprovalRequestsCompanion.insert(
            id: id,
            merchantId: merchantId,
            branchId: branchId,
            requestedByUserId: session.userId,
            actionType: actionType,
            targetEntityId: targetEntityId,
            targetEntityDescription: targetDescription,
            requestedValue: '$requestedValue',
            policyLimit: '$policyLimit',
            status: 'pending',
            transactionId: Value(transactionId),
            revisionNumber: Value(revisionNumber),
            payloadHash: Value(payloadHash),
            policyVersion: Value(policyVersion),
            expiresAt: Value(expiresAt),
            createdAt: Value(now),
          ),
        );
    final row = await (_db.select(_db.approvalRequests)
          ..where((r) => r.id.equals(id)))
        .getSingle();
    return (await _mapRowsToDecisions(merchantId, [row])).single;
  }

  @override
  Future<void> consumeDecision({
    required String merchantId,
    required String branchId,
    required String decisionId,
    required String transactionId,
    required String payloadHash,
    required String policyVersion,
  }) async {
    final expired = await _db.transaction(() async {
      final session = _staffAuth.activeSession;
      if (session == null ||
          session.merchantId != merchantId ||
          session.branchId != branchId) {
        throw StateError('جلسة الفرع غير صالحة لاستهلاك الموافقة');
      }
      final row = await (_db.select(_db.approvalRequests)
            ..where((r) => r.id.equals(decisionId)))
          .getSingleOrNull();
      if (row == null ||
          row.merchantId != merchantId ||
          row.branchId != branchId) {
        throw StateError('طلب الموافقة غير متاح في هذا الفرع');
      }
      final now = DateTime.now();
      if (row.expiresAt != null && !row.expiresAt!.isAfter(now)) {
        if (row.status == 'pending' || row.status == 'approved') {
          await (_db.update(_db.approvalRequests)
                ..where((r) => r.id.equals(decisionId)))
              .write(const ApprovalRequestsCompanion(status: Value('expired')));
        }
        return true;
      }
      if (row.status != 'approved') {
        throw StateError('طلب الموافقة غير معتمد أو تم استهلاكه بالفعل');
      }
      if ((row.transactionId != null && row.transactionId != transactionId) ||
          (row.payloadHash != null && row.payloadHash != payloadHash) ||
          (row.policyVersion != null && row.policyVersion != policyVersion)) {
        throw StateError('تغيّرت بيانات العملية أو السياسة بعد صدور الموافقة');
      }
      final cloud = cloudClient;
      if (cloud != null && cloud.supportsOwnerDecisions) {
        await cloud.consumeDecision(
          requestId: decisionId,
          transactionId: transactionId,
          payloadHash: payloadHash,
          policyVersion: policyVersion,
        );
      }
      final updated = await (_db.update(_db.approvalRequests)
            ..where(
              (r) =>
                  r.id.equals(decisionId) &
                  r.merchantId.equals(merchantId) &
                  r.branchId.equals(branchId) &
                  r.status.equals('approved'),
            ))
          .write(
            ApprovalRequestsCompanion(
              status: const Value('consumed'),
              consumedAt: Value(now),
              consumedTransactionId: Value(transactionId),
            ),
          );
      if (updated != 1) {
        throw StateError('تم استهلاك هذه الموافقة بالفعل');
      }
      return false;
    });
    if (expired) {
      throw StateError('انتهت صلاحية طلب الموافقة');
    }
  }

  Future<void> _recordDecision(
    StaffSession session,
    ApprovalRequest original,
    DecisionStatus decision,
    String? note,
  ) async {
    final expired = await _db.transaction(() async {
      await _verifyOwnerScope(session);
      final current = await _loadPendingDecision(session, original.id);
      if (original != current || _staffAuth.activeSession != session) {
        throw StateError('تغيّر الطلب أو انتهت جلسة المالك');
      }
      final now = DateTime.now();
      if (current.expiresAt != null && !current.expiresAt!.isAfter(now)) {
        await (_db.update(_db.approvalRequests)
              ..where((row) => _pendingDecision(row, session, original.id)))
            .write(
              ApprovalRequestsCompanion(
                status: const Value('expired'),
                resolvedAt: Value(now),
              ),
            );
        return true;
      }
      final cloud = cloudClient;
      var resolvedStatus = decision.name;
      var resolvedAt = now;
      if (cloud != null && cloud.supportsOwnerDecisions) {
        final serverResult = await cloud.resolveDecision(
          requestId: original.id,
          decision: decision.name,
          reviewerId: session.userId,
          note: note,
        );
        final statusRaw = serverResult['status'];
        if (statusRaw is String && statusRaw.isNotEmpty) {
          resolvedStatus = statusRaw;
        }
        final resolvedRaw = serverResult['resolved_at'];
        if (resolvedRaw is String) {
          resolvedAt = DateTime.tryParse(resolvedRaw) ?? now;
        }
      }
      final written =
          await (_db.update(
            _db.approvalRequests,
          )..where((row) => _pendingDecision(row, session, original.id))).write(
            ApprovalRequestsCompanion(
              status: Value(resolvedStatus),
              approvedByUserId: Value(session.userId),
              reviewerDeviceId: Value(session.deviceId),
              emergencyOverride: const Value(false),
              reason: Value(note),
              resolvedAt: Value(resolvedAt),
            ),
          );
      if (written != 1) throw StateError('سبق البت في هذا الطلب');

      if (cloud == null || !cloud.supportsOwnerDecisions) {
        await _syncRepo.enqueueEvent(
          merchantId: session.merchantId,
          branchId: session.branchId,
          entityType: 'decision_resolution',
          entityId: original.id,
          operation: 'insert',
          payload: {
            'requestId': original.id,
            'status': resolvedStatus,
            'reviewerId': session.userId,
            'reviewerDeviceId': session.deviceId,
            if (decision == DecisionStatus.rejected)
              'reason': note
            else
              'note': note,
            'transactionId': current.transactionId,
            'payloadHash': current.payloadHash,
            'policyVersion': current.policyVersion,
            'resolvedAt': resolvedAt.toIso8601String(),
          },
        );
      }
      if (_staffAuth.activeSession != session) {
        throw StateError('تغيّرت صلاحية جلسة المالك');
      }
      return false;
    });
    if (expired) {
      throw StateError('انتهت صلاحية هذا الطلب');
    }
  }

  Future<List<DecisionItem>> _mapRowsToDecisions(
    String merchantId,
    List<ApprovalRequest> rows,
  ) async {
    final branches = await (_db.select(
      _db.branches,
    )..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final branchMap = {for (final b in branches) b.id: b.name};

    final users = await (_db.select(
      _db.users,
    )..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final userMap = {for (final u in users) u.id: u.name};

    return rows.map((r) {
      final category = _mapActionTypeToCategory(r.actionType);
      final requestedValueInt = int.tryParse(r.requestedValue) ?? 0;
      final policyLimitInt = int.tryParse(r.policyLimit) ?? 0;

      DecisionStatus status = DecisionStatus.pending;
      if (r.status == 'approved' ||
          r.status == 'approvedLocally' ||
          r.status == 'emergencyOverride') {
        status = DecisionStatus.approved;
      } else if (r.status == 'rejected') {
        status = DecisionStatus.rejected;
      } else if (r.status == 'expired') {
        status = DecisionStatus.expired;
      } else if (r.status == 'cancelled') {
        status = DecisionStatus.cancelled;
      } else if (r.status == 'consumed') {
        status = DecisionStatus.consumed;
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
        resolvedBy: r.approvedByUserId != null
            ? userMap[r.approvedByUserId!] ?? r.approvedByUserId
            : null,
        resolvedAt: r.resolvedAt,
        transactionId: r.transactionId,
        payloadHash: r.payloadHash,
        policyVersion: r.policyVersion,
        expiresAt: r.expiresAt,
        reviewerDeviceId: r.reviewerDeviceId,
        isEmergencyOverride:
            r.emergencyOverride || r.status == 'emergencyOverride',
        consumedAt: r.consumedAt,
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
