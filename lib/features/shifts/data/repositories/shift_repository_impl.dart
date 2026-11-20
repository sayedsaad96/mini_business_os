import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/cash_shift.dart';
import '../../domain/models/shift_summary.dart';
import '../../domain/repositories/shift_repository.dart';

class ShiftRepositoryImpl implements ShiftRepository {
  final AppDatabase _db;
  final Uuid _uuid;

  ShiftRepositoryImpl(this._db, [Uuid? uuid]) : _uuid = uuid ?? const Uuid();

  @override
  Future<CashShift?> getActiveShift(String branchId) async {
    final entry = await (_db.select(_db.cashShifts)
          ..where((s) => s.branchId.equals(branchId) & s.status.equals('open'))
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(1))
        .getSingleOrNull();

    return entry != null ? _mapEntryToDomain(entry) : null;
  }

  @override
  Future<CashShift> openShift({
    required String merchantId,
    required String branchId,
    String? userId,
    String? deviceId,
    required Money openingCash,
  }) async {
    return await _db.transaction(() async {
      // 1. Verify no existing open shift for this branch
      final active = await getActiveShift(branchId);
      if (active != null) {
        throw StateError('توجد وردية مفتوحة بالفعل لهذا الفرع برقم #${active.shiftNumber}');
      }

      // 2. Determine next shift number
      final lastShift = await (_db.select(_db.cashShifts)
            ..where((s) => s.branchId.equals(branchId))
            ..orderBy([(s) => OrderingTerm.desc(s.shiftNumber)])
            ..limit(1))
          .getSingleOrNull();

      final nextNumber = (lastShift?.shiftNumber ?? 0) + 1;
      final shiftId = _uuid.v4();
      final now = DateTime.now();

      await _db.into(_db.cashShifts).insert(
            CashShiftsCompanion.insert(
              id: shiftId,
              merchantId: merchantId,
              branchId: branchId,
              userId: Value(userId),
              deviceId: Value(deviceId),
              shiftNumber: nextNumber,
              openedAt: now,
              openingCash: openingCash.minorUnits,
              status: const Value('open'),
              createdAt: Value(now),
            ),
          );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(userId ?? 'system'),
              action: 'shift_opened',
              entityType: 'shift',
              entityId: shiftId,
              detailsJson: Value('{"shiftNumber":$nextNumber,"openingCash":${openingCash.minorUnits}}'),
            ),
          );

      return CashShift(
        id: shiftId,
        merchantId: merchantId,
        branchId: branchId,
        userId: userId,
        deviceId: deviceId,
        shiftNumber: nextNumber,
        openedAt: now,
        openingCash: openingCash,
        status: ShiftStatus.open,
        createdAt: now,
      );
    });
  }

  @override
  Future<ShiftSummary> calculateShiftSummary(String shiftId) async {
    final shiftEntry = await (_db.select(_db.cashShifts)..where((s) => s.id.equals(shiftId))).getSingle();

    final fromDate = shiftEntry.openedAt;
    final toDate = shiftEntry.closedAt ?? DateTime.now();
    final branchId = shiftEntry.branchId;
    final cheques = _db.paymentCheques;
    final bankChequeVouchers = _db.selectOnly(cheques)
      ..addColumns([cheques.clearingPaymentId])
      ..where(cheques.merchantId.equals(shiftEntry.merchantId) & cheques.branchId.equals(branchId) &
          cheques.clearingPaymentId.isNotNull());

    // 1. Cash Sales payments
    final salesQuery = _db.selectOnly(_db.payments)
      ..where(_db.payments.branchId.equals(branchId) &
          _db.payments.paymentMethod.equals('cash') &
          _db.payments.createdAt.isBiggerOrEqualValue(fromDate) &
          _db.payments.createdAt.isSmallerOrEqualValue(toDate));
    final salesSumCol = _db.payments.amount.sum();
    salesQuery.addColumns([salesSumCol]);
    final salesResult = await salesQuery.getSingle();
    final cashSalesTotal = salesResult.read(salesSumCol) ?? 0;

    // 2. Cash Customer Collections ("قبضت")
    final collectionsQuery = _db.selectOnly(_db.partyTransactions)
      ..where(_db.partyTransactions.branchId.equals(branchId) &
          _db.partyTransactions.partyType.equals('customer') &
          _db.partyTransactions.transactionType.equals('payment_collection') &
          _db.partyTransactions.id.isNotInQuery(bankChequeVouchers) &
          _db.partyTransactions.createdAt.isBiggerOrEqualValue(fromDate) &
          _db.partyTransactions.createdAt.isSmallerOrEqualValue(toDate));
    final collectionsSumCol = _db.partyTransactions.amount.sum();
    collectionsQuery.addColumns([collectionsSumCol]);
    final collectionsResult = await collectionsQuery.getSingle();
    final cashCollectionsTotal = collectionsResult.read(collectionsSumCol) ?? 0;

    // 3. Cash Supplier Disbursements ("دفعت")
    final disbursementsQuery = _db.selectOnly(_db.partyTransactions)
      ..where(_db.partyTransactions.branchId.equals(branchId) &
          _db.partyTransactions.partyType.equals('supplier') &
          _db.partyTransactions.transactionType.equals('payment_settlement') &
          _db.partyTransactions.id.isNotInQuery(bankChequeVouchers) &
          _db.partyTransactions.createdAt.isBiggerOrEqualValue(fromDate) &
          _db.partyTransactions.createdAt.isSmallerOrEqualValue(toDate));
    final disbursementsSumCol = _db.partyTransactions.amount.sum();
    disbursementsQuery.addColumns([disbursementsSumCol]);
    final disbursementsResult = await disbursementsQuery.getSingle();
    final cashDisbursementsTotal = disbursementsResult.read(disbursementsSumCol) ?? 0;

    // 4. Cash Expenses ("صرفت")
    final expensesQuery = _db.selectOnly(_db.expenses)
      ..where(_db.expenses.branchId.equals(branchId) &
          _db.expenses.paymentMethod.equals('cash') &
          _db.expenses.expenseDate.isBiggerOrEqualValue(fromDate) &
          _db.expenses.expenseDate.isSmallerOrEqualValue(toDate));
    final expensesSumCol = _db.expenses.amount.sum();
    expensesQuery.addColumns([expensesSumCol]);
    final expensesResult = await expensesQuery.getSingle();
    final cashExpensesTotal = expensesResult.read(expensesSumCol) ?? 0;

    // 5. Cash Transfers (into / out of default cash drawer)
    final cashDrawer = await (_db.select(_db.moneyAccounts)
          ..where((m) => m.branchId.equals(branchId) & m.type.equals('cash'))
          ..limit(1))
        .getSingleOrNull();

    int transfersInTotal = 0;
    int transfersOutTotal = 0;

    if (cashDrawer != null) {
      final transfersInQuery = _db.selectOnly(_db.moneyTransfers)
        ..where(_db.moneyTransfers.branchId.equals(branchId) &
            _db.moneyTransfers.toAccountId.equals(cashDrawer.id) &
            _db.moneyTransfers.createdAt.isBiggerOrEqualValue(fromDate) &
            _db.moneyTransfers.createdAt.isSmallerOrEqualValue(toDate));
      final inSumCol = _db.moneyTransfers.amount.sum();
      transfersInQuery.addColumns([inSumCol]);
      final inRes = await transfersInQuery.getSingle();
      transfersInTotal = inRes.read(inSumCol) ?? 0;

      final transfersOutQuery = _db.selectOnly(_db.moneyTransfers)
        ..where(_db.moneyTransfers.branchId.equals(branchId) &
            _db.moneyTransfers.fromAccountId.equals(cashDrawer.id) &
            _db.moneyTransfers.createdAt.isBiggerOrEqualValue(fromDate) &
            _db.moneyTransfers.createdAt.isSmallerOrEqualValue(toDate));
      final outSumCol = _db.moneyTransfers.amount.sum();
      transfersOutQuery.addColumns([outSumCol]);
      final outRes = await transfersOutQuery.getSingle();
      transfersOutTotal = outRes.read(outSumCol) ?? 0;
    }

    return ShiftSummary(
      openingCash: Money(shiftEntry.openingCash),
      cashSales: Money(cashSalesTotal),
      cashCollections: Money(cashCollectionsTotal),
      cashDisbursements: Money(cashDisbursementsTotal),
      cashExpenses: Money(cashExpensesTotal),
      cashTransfersIn: Money(transfersInTotal),
      cashTransfersOut: Money(transfersOutTotal),
    );
  }

  @override
  Future<CashShift> closeShift({
    required String shiftId,
    required Money actualCash,
    String? closingNotes,
  }) async {
    return await _db.transaction(() async {
      final shift = await (_db.select(_db.cashShifts)..where((s) => s.id.equals(shiftId))).getSingle();
      if (shift.status == 'closed') {
        throw StateError('الوردية مقفلة بالفعل');
      }

      final summary = await calculateShiftSummary(shiftId);
      final variance = summary.calculateVariance(actualCash);
      final now = DateTime.now();

      await (_db.update(_db.cashShifts)..where((s) => s.id.equals(shiftId))).write(
        CashShiftsCompanion(
          closedAt: Value(now),
          expectedCash: Value(summary.expectedCash.minorUnits),
          actualCash: Value(actualCash.minorUnits),
          variance: Value(variance.minorUnits),
          status: const Value('closed'),
          closingNotes: Value(closingNotes),
        ),
      );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: shift.merchantId,
              branchId: Value(shift.branchId),
              userId: Value(shift.userId ?? 'system'),
              action: 'shift_closed',
              entityType: 'shift',
              entityId: shiftId,
              detailsJson: Value(
                '{"expected":${summary.expectedCash.minorUnits},"actual":${actualCash.minorUnits},"variance":${variance.minorUnits}}',
              ),
            ),
          );

      final updated = await (_db.select(_db.cashShifts)..where((s) => s.id.equals(shiftId))).getSingle();
      return _mapEntryToDomain(updated);
    });
  }

  @override
  Future<List<CashShift>> getShiftsHistory({
    required String branchId,
    int limit = 20,
  }) async {
    final entries = await (_db.select(_db.cashShifts)
          ..where((s) => s.branchId.equals(branchId))
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(limit))
        .get();

    return entries.map(_mapEntryToDomain).toList();
  }

  CashShift _mapEntryToDomain(CashShiftEntry entry) {
    return CashShift(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      userId: entry.userId,
      deviceId: entry.deviceId,
      shiftNumber: entry.shiftNumber,
      openedAt: entry.openedAt,
      openingCash: Money(entry.openingCash),
      closedAt: entry.closedAt,
      expectedCash: entry.expectedCash != null ? Money(entry.expectedCash!) : null,
      actualCash: entry.actualCash != null ? Money(entry.actualCash!) : null,
      variance: entry.variance != null ? Money(entry.variance!) : null,
      status: ShiftStatus.fromDbString(entry.status),
      closingNotes: entry.closingNotes,
      createdAt: entry.createdAt,
    );
  }
}
