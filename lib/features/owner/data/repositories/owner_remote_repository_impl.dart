import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../reports/domain/models/daily_closing_summary.dart';
import '../../../reports/domain/repositories/report_repository.dart';
import '../../../shifts/data/repositories/shift_repository_impl.dart';
import '../../../shifts/domain/repositories/shift_repository.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../../sync/domain/services/cloud_sync_client.dart';
import '../digest_metrics.dart';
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
  final bool Function()? usesOwnerDevice;
  final ShiftRepository? shiftRepo;
  static const _uuid = Uuid();
  static const _staleThreshold = Duration(minutes: 15);
  final _pendingPulses = <String, Future<OwnerCloudPulse?>>{};
  final _cloudBranchNames = <String, String>{};
  final _remotePendingCache = <String, DecisionItem>{};
  final _remoteDecisionsChanged = StreamController<void>.broadcast();

  bool get _isOwnerDevice =>
      cloudClient != null && (usesOwnerDevice?.call() ?? true);

  Future<bool> _ensureCloudDecisionsReady() async {
    final cloud = cloudClient;
    if (cloud == null) return false;
    if (cloud.supportsOwnerDecisions) return true;
    if (cloud is CloudSyncClient) {
      try {
        await (cloud as CloudSyncClient).checkConnection();
      } catch (_) {}
      return cloud.supportsOwnerDecisions;
    }
    return false;
  }

  @override
  Future<bool> checkRemoteApprovalAvailable() async {
    if (_isOwnerDevice) return false;
    return _ensureCloudDecisionsReady();
  }

  AppDatabase get _db => db;
  StaffAuthService get _staffAuth => staffAuth;
  SyncRepository get _syncRepo => syncRepo;

  OwnerRemoteRepositoryImpl({
    required this.db,
    required this.staffAuth,
    required this.syncRepo,
    required this.reports,
    this.cloudClient,
    this.usesOwnerDevice,
    this.shiftRepo,
  });

  @override
  Future<OwnerPulseMetrics> getPulseMetrics(
    String merchantId, {
    String? branchId,
  }) async {
    final cloud = cloudClient;
    if (cloud != null && (usesOwnerDevice?.call() ?? true)) {
      final session = _ownerSession(merchantId);
      // The screen and its subscription can request the same pulse together.
      final pulse = await _pendingPulses.putIfAbsent(
        session.id,
        () => cloud.fetchOwnerPulse().whenComplete(() {
          _pendingPulses.remove(session.id);
        }),
      );
      if (pulse == null ||
          pulse.merchantId != merchantId ||
          _ownerSession(merchantId).id != session.id ||
          pulse.branches.isEmpty ||
          pulse.branches.map((b) => b.branchId).toSet().length !=
              pulse.branches.length ||
          (branchId != null &&
              !pulse.branches.any((b) => b.branchId == branchId))) {
        throw StateError('Owner totals are unavailable for this scope');
      }
      return _remoteMetrics(pulse, branchId);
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
            .fold(
              0,
              (sum, shift) =>
                  sum + (expectedByShiftId[shift.id] ?? shift.openingCash),
            );
        branchSummaries.add(
          await _branchPulse(
            branch,
            summary,
            branchShift,
            expectedDrawerCash: drawerCash,
          ),
        );
      }
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchantId,
        branchId: branchId,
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
        freshness: const DataFreshness.local(),
      );
    });
  }

  OwnerPulseMetrics _remoteMetrics(OwnerCloudPulse pulse, String? selectedId) {
    final summaries = <BranchPulseSummary>[];
    final totals = <String, int>{};
    for (final branch in pulse.branches) {
      _cloudBranchNames[branch.branchId] = branch.branchName;
      final values = branch.totals;
      final at = branch.publishedAt;
      final missing =
          values == null || at == null || at.isAfter(pulse.serverTime);
      final freshness = missing
          ? DataFreshness.incomplete(lastSyncedAt: branch.lastAckAt)
          : pulse.serverTime.difference(at) >= _staleThreshold
          ? DataFreshness.stale(lastSyncedAt: at)
          : DataFreshness(lastSyncedAt: at, state: DataFreshnessState.live);
      if (!missing && (selectedId == null || selectedId == branch.branchId)) {
        for (final entry in values.entries) {
          totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
        }
      }
      summaries.add(
        BranchPulseSummary(
          branchId: branch.branchId,
          branchName: branch.branchName,
          businessTimeZone: branch.businessTimeZone,
          salesToday: missing ? 0 : values['sales']!,
          businessDate: branch.businessDate,
          collectionsToday: missing ? null : values['collections'],
          expensesToday: missing ? null : values['expenses'],
          cashVarianceToday: missing ? null : values['digest_variance'],
          profitToday: missing ? null : values['digest_profit'],
          salesCountToday: missing ? 0 : values['count']!,
          expectedDrawerCash: missing ? 0 : values['cash']!,
          demandRequests: missing ? null : values['demand_requests'],
          demandAvailable: missing ? null : values['demand_available'],
          demandRecoveredMinor: missing
              ? null
              : values['demand_recovered_minor'],
          hasActiveShift: !missing && values['shifts']! > 0,
          pendingApprovalsCount: branch.pendingApprovalsCount,
          lastSyncAt: freshness.lastSyncedAt,
          freshness: freshness,
        ),
      );
    }
    final included = summaries
        .where((b) => selectedId == null || selectedId == b.branchId)
        .toList();
    return OwnerPulseMetrics(
      totalSalesToday: totals['sales'] ?? 0,
      salesCountToday: totals['count'] ?? 0,
      totalCollectionsToday: totals['collections'] ?? 0,
      totalExpensesToday: totals['expenses'] ?? 0,
      totalReceivables: totals['receivables'] ?? 0,
      totalPayables: totals['payables'] ?? 0,
      totalCashInDrawers: totals['cash'] ?? 0,
      branchSummaries: summaries,
      freshness: _aggregateFreshness(included),
    );
  }

  DataFreshness _aggregateFreshness(List<BranchPulseSummary> branches) {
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

    return BranchPulseSummary(
      branchId: branch.id,
      branchName: branch.name,
      salesToday: summary.netSales.minorUnits,
      collectionsToday: summary.netCollections.minorUnits,
      expensesToday: summary.totalExpenses.minorUnits,
      businessDate: summary.date,
      cashVarianceToday: await settledVariance(
        _db,
        branch.merchantId,
        branch.id,
        summary.date,
        branch.businessTimeZone,
      ),
      profitToday: supportedProfit(summary),
      salesCountToday: summary.salesCount,
      expectedDrawerCash: expectedDrawerCash,
      businessTimeZone: branch.businessTimeZone,
      activeCashierName: cashier?.name,
      hasActiveShift: shift != null,
      pendingApprovalsCount: pending.read(count) ?? 0,
      isOnline: false,
      isLocalOnly: true,
      freshness: const DataFreshness.local(),
    );
  }

  Stream<int> _remoteTicks() async* {
    yield 0;
    yield* Stream.periodic(const Duration(seconds: 30), (i) => i + 1);
  }

  @override
  Stream<OwnerPulseMetrics> watchPulseMetrics(
    String merchantId, {
    String? branchId,
  }) {
    if (cloudClient != null && (usesOwnerDevice?.call() ?? true)) {
      // A paired owner has no local sale writes to trigger a Drift refresh.
      return _remoteTicks().asyncMap(
        (_) => getPulseMetrics(merchantId, branchId: branchId),
      );
    }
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
    if (_isOwnerDevice && await _ensureCloudDecisionsReady()) {
      final rows = await cloudClient!.fetchDecisions(
        branchId: branchId,
        status: 'pending',
        limit: 50,
      );
      final items = await _mapCloudRowsToDecisions(merchantId, rows);
      if (branchId == null) {
        _remotePendingCache.clear();
      } else {
        _remotePendingCache.removeWhere((_, item) => item.branchId == branchId);
      }
      for (final item in items) {
        _remotePendingCache[item.id] = item;
      }
      return items;
    }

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
    if (_isOwnerDevice) {
      late StreamController<List<DecisionItem>> controller;
      Timer? timer;
      StreamSubscription<void>? changedSub;
      StreamSubscription<List<DecisionItem>>? localSub;
      var cancelled = false;

      Future<void> emitRemote() async {
        try {
          final items = await getPendingDecisions(
            merchantId,
            branchId: branchId,
          );
          if (!cancelled && !controller.isClosed) {
            controller.add(items);
          }
        } catch (_) {
          // Explicit loadDecisions() surfaces remote fetch errors to the UI.
        }
      }

      controller = StreamController<List<DecisionItem>>(
        onListen: () {
          unawaited(() async {
            final ready = await _ensureCloudDecisionsReady();
            if (cancelled || controller.isClosed) return;
            if (ready) {
              unawaited(emitRemote());
              timer = Timer.periodic(
                const Duration(seconds: 10),
                (_) => unawaited(emitRemote()),
              );
              changedSub = _remoteDecisionsChanged.stream.listen(
                (_) => unawaited(emitRemote()),
              );
            } else {
              var query = _db.select(_db.approvalRequests)
                ..where((tbl) => tbl.merchantId.equals(merchantId))
                ..where((tbl) => tbl.status.equals('pending'))
                ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]);
              if (branchId != null) {
                query = query..where((tbl) => tbl.branchId.equals(branchId));
              }
              localSub = query
                  .watch()
                  .asyncMap((rows) => _mapRowsToDecisions(merchantId, rows))
                  .listen(
                    (items) {
                      if (!cancelled && !controller.isClosed) {
                        controller.add(items);
                      }
                    },
                    onError: (Object error, StackTrace stack) {
                      if (!cancelled && !controller.isClosed) {
                        controller.addError(error, stack);
                      }
                    },
                  );
            }
          }());
        },
        onCancel: () async {
          cancelled = true;
          timer?.cancel();
          await Future.wait<void>([
            if (changedSub != null) changedSub!.cancel(),
            if (localSub != null) localSub!.cancel(),
          ]);
        },
      );
      return controller.stream;
    }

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
    if (_isOwnerDevice && await _ensureCloudDecisionsReady()) {
      final rows = await cloudClient!.fetchDecisions(
        branchId: branchId,
        limit: limit,
      );
      final resolvedRows = rows
          .where((row) => row['status'] != 'pending')
          .toList();
      return _mapCloudRowsToDecisions(merchantId, resolvedRows);
    }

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
    if (_isOwnerDevice && await _ensureCloudDecisionsReady()) {
      final item = await _loadRemotePendingDecision(merchantId, decisionId);
      final needsPin = DecisionItem.requiresOwnerPin(
        item.category,
        item.requestedValue,
        percentage: item.percentage,
      );
      if (needsPin) {
        if (pin == null || pin.isEmpty) {
          throw StateError(
            l10n(
              'يتطلب هذا الإجراء إدخال رمز PIN المالك',
              'This action requires the owner PIN',
            ),
          );
        }
        final reviewer = await _staffAuth.verifyOverridePin(
          merchantId: merchantId,
          pin: pin,
          minimumRole: UserRole.owner,
        );
        if (reviewer?.id != session.userId) {
          throw StateError(
            l10n(
              'رمز PIN غير صحيح، تعذر إتمام الموافقة',
              'Incorrect PIN. Unable to complete approval',
            ),
          );
        }
      }
      final trimmedNote = note?.trim();
      final result = await cloudClient!.resolveDecision(
        requestId: decisionId,
        decision: DecisionStatus.approved.name,
        reviewerId: session.userId,
        note: trimmedNote,
      );
      _remotePendingCache.remove(decisionId);
      await _bestEffortUpdateLocalDecision(
        merchantId: merchantId,
        decisionId: decisionId,
        session: session,
        fallbackStatus: DecisionStatus.approved.name,
        note: trimmedNote,
        serverResult: result,
      );
      _remoteDecisionsChanged.add(null);
      return;
    }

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
        throw StateError(
          l10n(
            'يتطلب هذا الإجراء إدخال رمز PIN المالك',
            'This action requires the owner PIN',
          ),
        );
      }
      // Failed PIN attempts must survive an unsuccessful decision transaction.
      final reviewer = await _staffAuth.verifyOverridePin(
        merchantId: merchantId,
        pin: pin,
        minimumRole: UserRole.owner,
      );
      if (reviewer?.id != session.userId) {
        throw StateError(
          l10n(
            'رمز PIN غير صحيح، تعذر إتمام الموافقة',
            'Incorrect PIN. Unable to complete approval',
          ),
        );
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
    if (note.isEmpty) {
      throw StateError(
        l10n(
          'اذكر سبب رفض الطلب',
          'Provide a reason for rejecting the request',
        ),
      );
    }
    final session = _ownerSession(merchantId);
    if (_isOwnerDevice && await _ensureCloudDecisionsReady()) {
      await _loadRemotePendingDecision(merchantId, decisionId);
      final result = await cloudClient!.resolveDecision(
        requestId: decisionId,
        decision: DecisionStatus.rejected.name,
        reviewerId: session.userId,
        note: note,
      );
      _remotePendingCache.remove(decisionId);
      await _bestEffortUpdateLocalDecision(
        merchantId: merchantId,
        decisionId: decisionId,
        session: session,
        fallbackStatus: DecisionStatus.rejected.name,
        note: note,
        serverResult: result,
      );
      _remoteDecisionsChanged.add(null);
      return;
    }

    await _recordDecision(
      session,
      await _loadPendingDecision(session, decisionId),
      DecisionStatus.rejected,
      note,
    );
  }

  Future<DecisionItem> _loadRemotePendingDecision(
    String merchantId,
    String decisionId,
  ) async {
    final cached = _remotePendingCache[decisionId];
    if (cached != null) return cached;
    final refreshed = await getPendingDecisions(merchantId);
    final found = refreshed.where((item) => item.id == decisionId).firstOrNull;
    if (found == null) {
      throw StateError(
        l10n(
          'الطلب غير متاح أو سبق البت فيه',
          'Request is unavailable or already resolved',
        ),
      );
    }
    return found;
  }

  Future<void> _bestEffortUpdateLocalDecision({
    required String merchantId,
    required String decisionId,
    required StaffSession session,
    required String fallbackStatus,
    required String? note,
    required Map<String, dynamic> serverResult,
  }) async {
    try {
      final statusRaw = serverResult['status'];
      final resolvedStatus = statusRaw is String && statusRaw.isNotEmpty
          ? statusRaw
          : fallbackStatus;
      final resolvedRaw = serverResult['resolved_at'];
      final resolvedAt = resolvedRaw is String
          ? DateTime.tryParse(resolvedRaw) ?? DateTime.now()
          : DateTime.now();
      await (_db.update(_db.approvalRequests)..where(
            (row) =>
                row.id.equals(decisionId) &
                row.merchantId.equals(merchantId) &
                row.status.equals('pending'),
          ))
          .write(
            ApprovalRequestsCompanion(
              status: Value(resolvedStatus),
              approvedByUserId: Value(session.userId),
              reviewerDeviceId: Value(session.deviceId),
              emergencyOverride: const Value(false),
              reason: Value(note),
              resolvedAt: Value(resolvedAt),
            ),
          );
    } catch (_) {
      // Cloud decision is already committed on the server.
    }
  }

  StaffSession _ownerSession(String merchantId) {
    final session = _staffAuth.activeSession;
    if (_staffAuth.isLocked ||
        session == null ||
        session.merchantId != merchantId ||
        _staffAuth.activeUser?.role != UserRole.owner) {
      throw StateError(
        l10n(
          'يلزم تسجيل الدخول بحساب مالك الفرع',
          'You must sign in as the branch owner',
        ),
      );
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
    if (request == null) {
      throw StateError(
        l10n(
          'الطلب غير متاح في هذا الفرع',
          'Request is unavailable in this branch',
        ),
      );
    }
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
      throw StateError(
        l10n('تغيّرت صلاحية جلسة المالك', 'Owner session authority changed'),
      );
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
      throw StateError(
        l10n(
          'يلزم تسجيل الدخول بحساب الفرع لإنشاء طلب موافقة',
          'Sign in to a branch account to create an approval request',
        ),
      );
    }
    final existing =
        await (_db.select(_db.approvalRequests)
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
    if (cloud != null && await _ensureCloudDecisionsReady()) {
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
    await _db
        .into(_db.approvalRequests)
        .insertOnConflictUpdate(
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
    final row = await (_db.select(
      _db.approvalRequests,
    )..where((r) => r.id.equals(id))).getSingle();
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
        throw StateError(
          l10n(
            'جلسة الفرع غير صالحة لاستهلاك الموافقة',
            'Branch session is invalid to consume approval',
          ),
        );
      }
      final row = await (_db.select(
        _db.approvalRequests,
      )..where((r) => r.id.equals(decisionId))).getSingleOrNull();
      if (row == null ||
          row.merchantId != merchantId ||
          row.branchId != branchId) {
        throw StateError(
          l10n(
            'طلب الموافقة غير متاح في هذا الفرع',
            'Approval request is unavailable in this branch',
          ),
        );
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
        throw StateError(
          l10n(
            'طلب الموافقة غير معتمد أو تم استهلاكه بالفعل',
            'Approval request is not approved or already consumed',
          ),
        );
      }
      if ((row.transactionId != null && row.transactionId != transactionId) ||
          (row.payloadHash != null && row.payloadHash != payloadHash) ||
          (row.policyVersion != null && row.policyVersion != policyVersion)) {
        throw StateError(
          l10n(
            'تغيّرت بيانات العملية أو السياسة بعد صدور الموافقة',
            'Operation data or policy changed after approval',
          ),
        );
      }
      final cloud = cloudClient;
      if (cloud != null && await _ensureCloudDecisionsReady()) {
        await cloud.consumeDecision(
          requestId: decisionId,
          transactionId: transactionId,
          payloadHash: payloadHash,
          policyVersion: policyVersion,
        );
      }
      final updated =
          await (_db.update(_db.approvalRequests)..where(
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
        throw StateError(
          l10n(
            'تم استهلاك هذه الموافقة بالفعل',
            'This approval has already been consumed',
          ),
        );
      }
      return false;
    });
    if (expired) {
      throw StateError(
        l10n('انتهت صلاحية طلب الموافقة', 'Approval request has expired'),
      );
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
        throw StateError(
          l10n(
            'تغيّر الطلب أو انتهت جلسة المالك',
            'Request changed or owner session ended',
          ),
        );
      }
      final now = DateTime.now();
      if (current.expiresAt != null && !current.expiresAt!.isAfter(now)) {
        await (_db.update(
          _db.approvalRequests,
        )..where((row) => _pendingDecision(row, session, original.id))).write(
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
      if (written != 1) {
        throw StateError(
          l10n(
            'سبق البت في هذا الطلب',
            'This request has already been resolved',
          ),
        );
      }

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
        throw StateError(
          l10n('تغيّرت صلاحية جلسة المالك', 'Owner session authority changed'),
        );
      }
      return false;
    });
    if (expired) {
      throw StateError(
        l10n('انتهت صلاحية هذا الطلب', 'This request has expired'),
      );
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
        branchName: branchMap[r.branchId] ?? l10n('الفرع', 'Branch'),
        requesterId: r.requestedByUserId,
        requesterName: userMap[r.requestedByUserId] ?? l10n('موظف', 'Staff'),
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

  Future<List<DecisionItem>> _mapCloudRowsToDecisions(
    String merchantId,
    List<Map<String, dynamic>> rows,
  ) async {
    final branches = await (_db.select(
      _db.branches,
    )..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final branchMap = {
      ..._cloudBranchNames,
      for (final b in branches) b.id: b.name,
    };

    final users = await (_db.select(
      _db.users,
    )..where((tbl) => tbl.merchantId.equals(merchantId))).get();
    final userMap = {for (final u in users) u.id: u.name};

    int parseInt(Object? raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw?.toString() ?? '') ?? 0;
    }

    DateTime? parseDate(Object? raw) {
      if (raw == null) return null;
      return DateTime.tryParse(raw.toString())?.toLocal();
    }

    return rows.map((row) {
      final actionType = row['action_type']?.toString() ?? 'discount';
      final category = _mapActionTypeToCategory(actionType);
      final description = row['target_description']?.toString() ?? '';
      final branchId = row['branch_id']?.toString() ?? '';
      final requesterId = row['requested_by']?.toString() ?? '';
      final reviewerId = row['reviewer_id']?.toString();
      final statusRaw = row['status']?.toString() ?? 'pending';

      final status = switch (statusRaw) {
        'approved' || 'approvedLocally' || 'emergencyOverride' =>
          DecisionStatus.approved,
        'rejected' => DecisionStatus.rejected,
        'expired' => DecisionStatus.expired,
        'cancelled' => DecisionStatus.cancelled,
        'consumed' => DecisionStatus.consumed,
        _ => DecisionStatus.pending,
      };

      final rowBranchName = row['branch_name']?.toString();
      final branchName = (rowBranchName != null && rowBranchName.isNotEmpty)
          ? rowBranchName
          : (branchMap[branchId] ?? l10n('الفرع', 'Branch'));

      return DecisionItem(
        id: row['id']?.toString() ?? '',
        branchId: branchId,
        branchName: branchName,
        requesterId: requesterId,
        requesterName: userMap[requesterId] ??
            (requesterId.isNotEmpty ? requesterId : l10n('موظف', 'Staff')),
        category: category,
        title: _buildDecisionTitle(category, description),
        description: description,
        requestedValue: parseInt(row['requested_value']),
        thresholdLimit: parseInt(row['policy_limit']),
        createdAt: parseDate(row['created_at']) ?? DateTime.now(),
        status: status,
        resolutionNote: row['reason']?.toString(),
        resolvedBy: reviewerId != null && reviewerId.isNotEmpty
            ? (userMap[reviewerId] ?? reviewerId)
            : null,
        resolvedAt: parseDate(row['resolved_at']),
        transactionId: row['transaction_id']?.toString(),
        payloadHash: row['payload_hash']?.toString(),
        policyVersion: row['policy_version']?.toString(),
        expiresAt: parseDate(row['expires_at']),
        reviewerDeviceId: row['reviewer_device_id']?.toString(),
        isEmergencyOverride:
            row['emergency_override'] == true ||
            statusRaw == 'emergencyOverride',
        consumedAt: parseDate(row['consumed_at']),
      );
    }).toList();
  }

  DecisionCategory _mapActionTypeToCategory(String actionType) {
    switch (actionType) {
      case 'discount':
      case 'priceOverride':
        return DecisionCategory.discountOverride;
      case 'credit_limit':
        return DecisionCategory.creditLimitOverride;
      case 'expense':
        return DecisionCategory.largeExpense;
      case 'refund':
      case 'return':
      case 'cancellation':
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
        return l10n('طلب خصم إضافي', 'Extra Discount Request');
      case DecisionCategory.creditLimitOverride:
        return l10n('تجاوز حد الائتمان', 'Credit Limit Override');
      case DecisionCategory.largeExpense:
        return l10n('طلب صرف مصروف', 'Expense Approval Request');
      case DecisionCategory.unusualReturn:
        return l10n('مرتجع استثنائي', 'Unusual Return');
      case DecisionCategory.shiftVariance:
        return l10n('فرق إغلاق وردية', 'Shift Close Variance');
    }
  }
}
