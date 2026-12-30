import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../domain/models/cash_shift.dart';
import '../../domain/models/shift_summary.dart';
import '../../domain/repositories/shift_repository.dart';

class ShiftRepositoryImpl implements ShiftRepository {
  final AppDatabase _db;
  final PostingAuthority? _openingAuthority;
  final Uuid _uuid;

  ShiftRepositoryImpl(
    AppDatabase db,
    PostingAuthority openingAuthority, [
    Uuid? uuid,
  ]) : this._(db, openingAuthority, uuid);

  ShiftRepositoryImpl.forTesting(AppDatabase db, [Uuid? uuid])
    : this._(db, null, uuid);

  ShiftRepositoryImpl._(this._db, this._openingAuthority, Uuid? uuid)
    : _uuid = uuid ?? const Uuid();

  @override
  Future<CashShift?> getActiveShift(String branchId) async {
    final entry =
        await (_db.select(_db.cashShifts)
              ..where(
                (s) =>
                    s.branchId.equals(branchId) &
                    s.status.isIn(['open', 'close_pending_approval']),
              )
              ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
              ..limit(1))
            .getSingleOrNull();

    if (entry == null) return null;
    final currency = await resolveMerchantCurrency(_db, entry.merchantId);
    return _mapEntryToDomain(entry, currency: currency);
  }

  @override
  Future<CashShift> openShift({
    required String merchantId,
    required String branchId,
    String? userId,
    String? deviceId,
    required Money openingCash,
  }) async {
    final authority = _openingAuthority;
    final sessionId = authority?.captureSession();
    final shiftId = _uuid.v4();
    if (openingCash.isNegative) {
      throw ArgumentError(
        l10n(
          'نقدية بداية الوردية يجب ألا تكون سالبة',
          'Opening cash cannot be negative',
        ),
      );
    }
    return await _db.transaction(() async {
      final posting = authority == null
          ? null
          : await authority.resolve(
              PostingRequest(
                transactionId: shiftId,
                action: shiftOpenAction,
                payloadHash:
                    '${openingCash.currency.code}:${openingCash.minorUnits}',
                merchantId: merchantId,
                branchId: branchId,
                sessionId: sessionId,
              ),
              sessionId!,
            );
      if (posting != null &&
          ((userId != null && userId != posting.actorId) ||
              (deviceId != null && deviceId != posting.deviceId))) {
        throw StateError(
          l10n(
            'الوردية يجب أن تخص الموظف والجهاز الحاليين',
            'Shift must belong to the current staff member and device',
          ),
        );
      }
      final openedBy = posting?.actorId ?? userId;
      final registeredDevice = posting?.deviceId ?? deviceId;
      final active =
          await (_db.select(_db.cashShifts)
                ..where(
                  (row) =>
                      row.merchantId.equals(merchantId) &
                      row.branchId.equals(branchId) &
                      row.status.isIn(['open', 'close_pending_approval']),
                )
                ..limit(1))
              .getSingleOrNull();
      if (active != null) {
        throw StateError(
          l10n(
            'أقفل الوردية رقم ${active.shiftNumber} قبل فتح وردية جديدة',
            'Close shift #${active.shiftNumber} before opening a new one',
          ),
        );
      }

      // 2. Determine next shift number
      final lastShift =
          await (_db.select(_db.cashShifts)
                ..where((s) => s.branchId.equals(branchId))
                ..orderBy([(s) => OrderingTerm.desc(s.shiftNumber)])
                ..limit(1))
              .getSingleOrNull();

      final nextNumber = (lastShift?.shiftNumber ?? 0) + 1;
      final now = DateTime.now();

      await _db
          .into(_db.cashShifts)
          .insert(
            CashShiftsCompanion.insert(
              id: shiftId,
              merchantId: merchantId,
              branchId: branchId,
              userId: Value(openedBy),
              deviceId: Value(registeredDevice),
              shiftNumber: nextNumber,
              openedAt: now,
              openingCash: openingCash.minorUnits,
              status: const Value('open'),
              createdAt: Value(now),
            ),
          );

      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              userId: Value(openedBy ?? 'system'),
              action: 'shift_opened',
              entityType: 'shift',
              entityId: shiftId,
              detailsJson: Value(
                '{"shiftNumber":$nextNumber,"openingCash":${openingCash.minorUnits}}',
              ),
            ),
          );

      if (posting != null) authority!.verifyCurrentSession(posting);
      return CashShift(
        id: shiftId,
        merchantId: merchantId,
        branchId: branchId,
        userId: openedBy,
        deviceId: registeredDevice,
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
    final shiftEntry = await (_db.select(
      _db.cashShifts,
    )..where((s) => s.id.equals(shiftId))).getSingle();

    final fromDate = shiftEntry.openedAt;
    final toDate = shiftEntry.closedAt ?? DateTime.now();
    final branchId = shiftEntry.branchId;
    final cheques = _db.paymentCheques;
    final bankChequeVouchers = _db.selectOnly(cheques)
      ..addColumns([cheques.clearingPaymentId])
      ..where(
        cheques.merchantId.equals(shiftEntry.merchantId) &
            cheques.branchId.equals(branchId) &
            cheques.clearingPaymentId.isNotNull(),
      );

    // 1. Cash Sales payments
    final cashAccounts = _db.selectOnly(_db.moneyAccounts)
      ..addColumns([_db.moneyAccounts.id])
      ..where(
        _db.moneyAccounts.merchantId.equals(shiftEntry.merchantId) &
            _db.moneyAccounts.branchId.equals(branchId) &
            _db.moneyAccounts.type.equals('cash'),
      );
    final salesQuery = _db.selectOnly(_db.payments)
      ..where(
        _db.payments.merchantId.equals(shiftEntry.merchantId) &
            _db.payments.branchId.equals(branchId) &
            _db.payments.moneyAccountId.isInQuery(cashAccounts) &
            _db.payments.createdAt.isBiggerOrEqualValue(fromDate) &
            _db.payments.createdAt.isSmallerOrEqualValue(toDate),
      );
    final salesSumCol = _db.payments.amount.sum();
    salesQuery.addColumns([salesSumCol]);
    final salesResult = await salesQuery.getSingle();
    final cashSalesTotal = salesResult.read(salesSumCol) ?? 0;

    // 2. Cash Customer Collections ("قبضت")
    final collectionsQuery = _db.selectOnly(_db.partyTransactions)
      ..where(
        _db.partyTransactions.merchantId.equals(shiftEntry.merchantId) &
            _db.partyTransactions.branchId.equals(branchId) &
            _db.partyTransactions.moneyAccountId.isInQuery(cashAccounts) &
            _db.partyTransactions.partyType.equals('customer') &
            _db.partyTransactions.transactionType.equals('payment_collection') &
            _db.partyTransactions.id.isNotInQuery(bankChequeVouchers) &
            _db.partyTransactions.createdAt.isBiggerOrEqualValue(fromDate) &
            _db.partyTransactions.createdAt.isSmallerOrEqualValue(toDate),
      );
    final collectionsSumCol = _db.partyTransactions.amount.sum();
    collectionsQuery.addColumns([collectionsSumCol]);
    final collectionsResult = await collectionsQuery.getSingle();
    final cashCollectionsTotal = collectionsResult.read(collectionsSumCol) ?? 0;

    // 3. Cash Supplier Disbursements ("دفعت")
    final disbursementsQuery = _db.selectOnly(_db.partyTransactions)
      ..where(
        _db.partyTransactions.merchantId.equals(shiftEntry.merchantId) &
            _db.partyTransactions.branchId.equals(branchId) &
            _db.partyTransactions.moneyAccountId.isInQuery(cashAccounts) &
            _db.partyTransactions.partyType.equals('supplier') &
            _db.partyTransactions.transactionType.equals('payment_settlement') &
            _db.partyTransactions.id.isNotInQuery(bankChequeVouchers) &
            _db.partyTransactions.createdAt.isBiggerOrEqualValue(fromDate) &
            _db.partyTransactions.createdAt.isSmallerOrEqualValue(toDate),
      );
    final disbursementsSumCol = _db.partyTransactions.amount.sum();
    disbursementsQuery.addColumns([disbursementsSumCol]);
    final disbursementsResult = await disbursementsQuery.getSingle();
    final cashDisbursementsTotal =
        disbursementsResult.read(disbursementsSumCol) ?? 0;

    // 4. Cash Expenses ("صرفت")
    final expensesQuery = _db.selectOnly(_db.expenses)
      ..where(
        _db.expenses.branchId.equals(branchId) &
            _db.expenses.paymentMethod.equals('cash') &
            _db.expenses.expenseDate.isBiggerOrEqualValue(fromDate) &
            _db.expenses.expenseDate.isSmallerOrEqualValue(toDate),
      );
    final expensesSumCol = _db.expenses.amount.sum();
    expensesQuery.addColumns([expensesSumCol]);
    final expensesResult = await expensesQuery.getSingle();
    final cashExpensesTotal = expensesResult.read(expensesSumCol) ?? 0;

    final movements = _db.moneyAccountMovements;
    final refunded = movements.signedAmount.sum();
    final refundsQuery = _db.selectOnly(movements)
      ..addColumns([movements.kind, refunded])
      ..where(
        movements.shiftId.equals(shiftId) &
            movements.merchantId.equals(shiftEntry.merchantId) &
            movements.branchId.equals(branchId) &
            ((movements.kind.equals('customer_refund') &
                    movements.signedAmount.isSmallerThanValue(0)) |
                (movements.kind.equals('supplier_refund') &
                    movements.signedAmount.isBiggerThanValue(0))),
      )
      ..groupBy([movements.kind]);
    final cashRefunds = {
      for (final row in await refundsQuery.get())
        row.read(movements.kind): row.read(refunded) ?? 0,
    };

    // 5. Cash Transfers (into / out of default cash drawer)
    final cashDrawer =
        await (_db.select(_db.moneyAccounts)
              ..where(
                (m) => m.branchId.equals(branchId) & m.type.equals('cash'),
              )
              ..limit(1))
            .getSingleOrNull();

    int transfersInTotal = 0;
    int transfersOutTotal = 0;

    if (cashDrawer != null) {
      final transfersInQuery = _db.selectOnly(_db.moneyTransfers)
        ..where(
          _db.moneyTransfers.branchId.equals(branchId) &
              _db.moneyTransfers.toAccountId.equals(cashDrawer.id) &
              _db.moneyTransfers.createdAt.isBiggerOrEqualValue(fromDate) &
              _db.moneyTransfers.createdAt.isSmallerOrEqualValue(toDate),
        );
      final inSumCol = _db.moneyTransfers.amount.sum();
      transfersInQuery.addColumns([inSumCol]);
      final inRes = await transfersInQuery.getSingle();
      transfersInTotal = inRes.read(inSumCol) ?? 0;

      final transfersOutQuery = _db.selectOnly(_db.moneyTransfers)
        ..where(
          _db.moneyTransfers.branchId.equals(branchId) &
              _db.moneyTransfers.fromAccountId.equals(cashDrawer.id) &
              _db.moneyTransfers.createdAt.isBiggerOrEqualValue(fromDate) &
              _db.moneyTransfers.createdAt.isSmallerOrEqualValue(toDate),
        );
      final outSumCol = _db.moneyTransfers.amount.sum();
      transfersOutQuery.addColumns([outSumCol]);
      final outRes = await transfersOutQuery.getSingle();
      transfersOutTotal = outRes.read(outSumCol) ?? 0;
    }

    final currency = await resolveMerchantCurrency(_db, shiftEntry.merchantId);
    return ShiftSummary(
      openingCash: Money(shiftEntry.openingCash, currency: currency),
      cashSales: Money(cashSalesTotal, currency: currency),
      cashCollections: Money(cashCollectionsTotal, currency: currency),
      cashDisbursements: Money(cashDisbursementsTotal, currency: currency),
      cashExpenses: Money(cashExpensesTotal, currency: currency),
      cashRefunds: Money(-(cashRefunds['customer_refund'] ?? 0), currency: currency),
      cashSupplierRefunds: Money(cashRefunds['supplier_refund'] ?? 0, currency: currency),
      cashTransfersIn: Money(transfersInTotal, currency: currency),
      cashTransfersOut: Money(transfersOutTotal, currency: currency),
    );
  }

  @override
  Future<CashShift> closeShift({
    required String shiftId,
    required Money actualCash,
    String? closingNotes,
    String? approvalId,
    String? sessionId,
  }) async {
    if (actualCash.isNegative) {
      throw ArgumentError(
        l10n(
          'النقدية الفعلية لا يمكن أن تكون سالبة',
          'Actual cash cannot be negative',
        ),
      );
    }
    final authority = _openingAuthority;
    final captured = sessionId ?? authority?.captureSession();
    PostingApprovalRequired? review;
    final result = await _db.transaction(() async {
      final shift = await (_db.select(
        _db.cashShifts,
      )..where((s) => s.id.equals(shiftId))).getSingle();
      if (shift.status == 'closed') {
        throw StateError(
          l10n('الوردية مقفلة بالفعل', 'Shift is already closed'),
        );
      }
      if (shift.status != 'open' && shift.status != 'close_pending_approval') {
        throw StateError(l10n('حالة الوردية غير صالحة', 'Invalid shift status'));
      }
      final context = authority == null
          ? null
          : await authority.resolve(
              PostingRequest(
                transactionId: shiftId,
                action: shiftCloseAction,
                payloadHash: 'resolve',
                merchantId: shift.merchantId,
                branchId: shift.branchId,
                sessionId: captured,
                shiftCloseTerms: ShiftCloseApprovalTerms(
                  documentRevision: shiftId,
                  amountMinor: 0,
                  currency: actualCash.currency.code,
                ),
              ),
              captured!,
            );
      if (context != null) {
        final open = shift.status == 'open';
        final actor = shift.userId == null && open
            ? await (_db.select(_db.users)
              ..where((user) => user.id.equals(context.actorId))).getSingle()
            : null;
        final matchesStaff = shift.userId == context.actorId || actor?.role == 'owner';
        final matchesDevice = shift.deviceId == context.deviceId || (open && shift.deviceId == null);
        if (!matchesStaff || !matchesDevice) {
          throw StateError(
            l10n(
              'الوردية تخص موظفاً أو جهازاً آخر',
              'Shift belongs to another staff member or device',
            ),
          );
        }
        if (shift.userId == null || shift.deviceId == null) {
          await (_db.update(_db.cashShifts)..where((s) => s.id.equals(shiftId))).write(
            CashShiftsCompanion(userId: Value(context.actorId), deviceId: Value(context.deviceId)),
          );
        }
      }
      final summary = await calculateShiftSummary(shiftId);
      final expected = shift.status == 'close_pending_approval'
          ? shift.expectedCash!
          : summary.expectedCash.minorUnits;
      if (shift.status == 'close_pending_approval' &&
          (shift.actualCash != actualCash.minorUnits ||
              shift.closingNotes != closingNotes)) {
        throw StateError(
          l10n('تغيّر عد النقدية المعلق', 'Pending cash count has changed'),
        );
      }
      final variance = actualCash.minorUnits - expected;
      final payload = jsonEncode([
        shiftId,
        expected,
        actualCash.minorUnits,
        variance,
        actualCash.currency.code,
        closingNotes,
      ]);
      if (context != null) {
        final request = PostingRequest(
          transactionId: shiftId,
          action: shiftCloseAction,
          payloadHash: payload,
          approvalId: approvalId,
          merchantId: shift.merchantId,
          branchId: shift.branchId,
          sessionId: captured,
          shiftCloseTerms: ShiftCloseApprovalTerms(
            documentRevision: payload,
            amountMinor: variance.abs(),
            currency: actualCash.currency.code,
          ),
        );
        try {
          await authority!.authorize(request, context);
        } on PostingApprovalRequired catch (required) {
          if (shift.status == 'open') {
            await (_db.update(
              _db.cashShifts,
            )..where((s) => s.id.equals(shiftId))).write(
              CashShiftsCompanion(
                expectedCash: Value(expected),
                actualCash: Value(actualCash.minorUnits),
                variance: Value(variance),
                closingNotes: Value(closingNotes),
                status: const Value('close_pending_approval'),
              ),
            );
            await _db
                .into(_db.auditLogs)
                .insert(
                  AuditLogsCompanion.insert(
                    id: _uuid.v4(),
                    merchantId: shift.merchantId,
                    branchId: Value(shift.branchId),
                    userId: Value(context.actorId),
                    action: 'shift_close_pending',
                    entityType: 'shift',
                    entityId: shiftId,
                    detailsJson: Value(jsonEncode({'sessionId': captured})),
                  ),
                );
          }
          authority!.verifyCurrentSession(context);
          review = required;
          return null;
        }
      }
      final now = DateTime.now();
      await (_db.update(
        _db.cashShifts,
      )..where((s) => s.id.equals(shiftId))).write(
        CashShiftsCompanion(
          closedAt: Value(now),
          expectedCash: Value(expected),
          actualCash: Value(actualCash.minorUnits),
          variance: Value(variance),
          status: const Value('closed'),
          closingNotes: Value(closingNotes),
        ),
      );
      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: shift.merchantId,
              branchId: Value(shift.branchId),
              userId: Value(context?.actorId ?? shift.userId ?? 'system'),
              action: 'shift_closed',
              entityType: 'shift',
              entityId: shiftId,
              detailsJson: Value(
                jsonEncode({
                  'expected': expected,
                  'actual': actualCash.minorUnits,
                  'variance': variance,
                  'approvalId': approvalId,
                }),
              ),
            ),
          );
      if (context != null) authority!.verifyCurrentSession(context);
      final closedEntry = await (_db.select(
        _db.cashShifts,
      )..where((s) => s.id.equals(shiftId))).getSingle();
      final currency = await resolveMerchantCurrency(_db, closedEntry.merchantId);
      return _mapEntryToDomain(closedEntry, currency: currency);
    });
    if (review != null) throw review!;
    return result!;
  }

  @override
  Future<List<CashShift>> getShiftsHistory({
    required String branchId,
    int limit = 20,
  }) async {
    final entries =
        await (_db.select(_db.cashShifts)
              ..where((s) => s.branchId.equals(branchId))
              ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
              ..limit(limit))
            .get();

    final currencies = await resolveMerchantCurrencies(
      _db,
      entries.map((entry) => entry.merchantId),
    );
    return entries
        .map(
          (entry) => _mapEntryToDomain(
            entry,
            currency: currencies[entry.merchantId] ?? Currency.egp,
          ),
        )
        .toList();
  }

  CashShift _mapEntryToDomain(
    CashShiftEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return CashShift(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      userId: entry.userId,
      deviceId: entry.deviceId,
      shiftNumber: entry.shiftNumber,
      openedAt: entry.openedAt,
      openingCash: Money(entry.openingCash, currency: currency),
      closedAt: entry.closedAt,
      expectedCash: entry.expectedCash != null
          ? Money(entry.expectedCash!, currency: currency)
          : null,
      actualCash: entry.actualCash != null
          ? Money(entry.actualCash!, currency: currency)
          : null,
      variance: entry.variance != null
          ? Money(entry.variance!, currency: currency)
          : null,
      status: ShiftStatus.fromDbString(entry.status),
      closingNotes: entry.closingNotes,
      createdAt: entry.createdAt,
    );
  }
}
