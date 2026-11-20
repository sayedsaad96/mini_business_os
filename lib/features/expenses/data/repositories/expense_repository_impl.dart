import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/expense.dart';
import '../../domain/repositories/expense_repository.dart';

class ExpenseRepositoryImpl implements ExpenseRepository {
  final AppDatabase _db;
  final PostingAuthority _authority;
  final Uuid _uuid;

  ExpenseRepositoryImpl(this._db, this._authority, [Uuid? uuid])
    : _uuid = uuid ?? const Uuid();

  @override
  Future<void> recordExpense(Expense expense, {String? approvalId}) async {
    final sessionId = _authority.captureSession();
    if (!expense.amount.isPositive) {
      throw ArgumentError('يجب أن يكون مبلغ المصروف أكبر من الصفر');
    }
    final hash = _expenseHash(expense);
    PostingRequest request([String? shiftId]) => PostingRequest(
      transactionId: expense.id,
      action: expenseRecordAction,
      payloadHash: hash,
      approvalId: approvalId,
      merchantId: expense.merchantId,
      branchId: expense.branchId,
      sessionId: sessionId,
      expenseTerms: ExpenseApprovalTerms(
        documentRevision: expense.createdAt.microsecondsSinceEpoch.toString(),
        amountMinor: expense.amount.minorUnits,
        currency: expense.amount.currency.code,
        categoryName: expense.categoryName,
        shiftId: shiftId,
      ),
    );

    await _db.transaction(() async {
      final initialRequest = request();
      final posting = await _authority.resolve(initialRequest, sessionId);
      if (await _isRecordedRetry(initialRequest, posting)) {
        _authority.verifyCurrentSession(posting);
        return;
      }
      final shiftId = await _requireAccount(posting, expense.moneyAccountId);
      await _authority.authorize(request(shiftId), posting);
      await _db
          .into(_db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: expense.id,
              merchantId: posting.merchantId,
              branchId: posting.branchId,
              moneyAccountId: expense.moneyAccountId,
              categoryId: expense.categoryId,
              categoryName: expense.categoryName,
              amount: expense.amount.minorUnits,
              paymentMethod: Value(expense.paymentMethod),
              recipientName: Value(expense.recipientName),
              receiptNumber: Value(expense.receiptNumber),
              notes: Value(expense.notes),
              expenseDate: expense.expenseDate,
              createdAt: Value(expense.createdAt),
            ),
          );
      await _postMovement(
        posting,
        expenseId: expense.id,
        accountId: expense.moneyAccountId,
        signedAmount: -expense.amount.minorUnits,
        kind: 'expense',
        effectiveAt: expense.expenseDate,
        currency: expense.amount.currency.code,
      );
      await _recordEffects(
        posting,
        expense.id,
        action: 'expense_recorded',
        operation: 'insert',
        recordedAt: expense.createdAt,
        details: {
          'id': expense.id,
          'amount': expense.amount.minorUnits,
          'currency': expense.amount.currency.code,
          'category': expense.categoryName,
          'account': expense.moneyAccountId,
          'date': expense.expenseDate.toIso8601String(),
          'shiftId': ?shiftId,
          'approvalId': ?approvalId,
          'requestHash': hash,
        },
      );
      _authority.verifyCurrentSession(posting);
    });
  }

  String _expenseHash(Expense expense) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            'expense-v1',
            expense.id,
            expense.merchantId,
            expense.branchId,
            expense.moneyAccountId,
            expense.categoryId,
            expense.categoryName,
            expense.amount.minorUnits,
            expense.amount.currency.code,
            expense.paymentMethod,
            expense.recipientName,
            expense.receiptNumber,
            expense.notes,
            expense.expenseDate.microsecondsSinceEpoch,
            expense.createdAt.microsecondsSinceEpoch,
          ]),
        ),
      )
      .toString();

  Future<bool> _isRecordedRetry(
    PostingRequest request,
    PostingContext posting,
  ) async {
    final movements = _db.moneyAccountMovements;
    final prior =
        await (_db.selectOnly(movements)
              ..addColumns([movements.id])
              ..where(
                movements.transactionId.equals(request.transactionId) &
                    movements.merchantId.equals(posting.merchantId) &
                    movements.branchId.equals(posting.branchId) &
                    movements.kind.equals('expense'),
              )
              ..limit(1))
            .getSingleOrNull();
    if (prior == null) return false;
    final audit =
        await (_db.select(_db.auditLogs)..where(
              (row) =>
                  row.merchantId.equals(posting.merchantId) &
                  row.branchId.equals(posting.branchId) &
                  row.action.equals('expense_recorded') &
                  row.entityType.equals('expense') &
                  row.entityId.equals(request.transactionId),
            ))
            .getSingleOrNull();
    if (audit == null) throw StateError('معرّف المصروف مرتبط بعملية سابقة');
    Object? details;
    try {
      details = jsonDecode(audit.detailsJson ?? 'null');
    } on FormatException {
      details = null;
    }
    if (audit.userId != posting.actorId ||
        details is! Map<String, dynamic> ||
        details['requestHash'] != request.payloadHash ||
        details['deviceId'] != posting.deviceId ||
        details['sessionId'] != posting.sessionId ||
        details['approvalId'] != request.approvalId) {
      throw StateError('معرّف المصروف مرتبط بعملية مختلفة');
    }
    return true;
  }

  Future<String?> _requireAccount(
    PostingContext posting,
    String accountId,
  ) async {
    final account =
        await (_db.select(_db.moneyAccounts)..where(
              (row) =>
                  row.id.equals(accountId) &
                  row.merchantId.equals(posting.merchantId) &
                  row.branchId.equals(posting.branchId) &
                  row.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (account == null) {
      throw StateError('خزينة المصروف غير متاحة في هذا الفرع');
    }
    if (account.type != 'cash') return null;
    final shift =
        await (_db.select(_db.cashShifts)..where(
              (row) =>
                  row.merchantId.equals(posting.merchantId) &
                  row.branchId.equals(posting.branchId) &
                  row.status.isIn(['open', 'close_pending_approval']),
            ))
            .get();
    final open = shift.singleOrNull;
    if (open == null ||
        open.status != 'open' ||
        open.userId != posting.actorId ||
        open.deviceId != posting.deviceId) {
      throw StateError('يلزم وجود وردية نقدية مفتوحة للموظف على هذا الجهاز');
    }
    return open.id;
  }

  Future<void> _postMovement(
    PostingContext posting, {
    required String expenseId,
    required String accountId,
    required int signedAmount,
    required String kind,
    required DateTime effectiveAt,
    String? currency,
  }) => MoneyAccountLedger(_db).post(
    merchantId: posting.merchantId,
    branchId: posting.branchId,
    accountId: accountId,
    transactionId: expenseId,
    kind: kind,
    signedAmount: signedAmount,
    effectiveAt: effectiveAt,
    currency: currency,
    actorId: posting.actorId,
    deviceId: posting.deviceId,
    sessionId: posting.sessionId,
  );

  Future<void> _recordEffects(
    PostingContext posting,
    String expenseId, {
    required String action,
    required String operation,
    required DateTime recordedAt,
    required Map<String, Object?> details,
  }) async {
    final payload = jsonEncode({
      ...details,
      'actorId': posting.actorId,
      'deviceId': posting.deviceId,
      'sessionId': posting.sessionId,
    });
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: posting.merchantId,
            branchId: Value(posting.branchId),
            userId: Value(posting.actorId),
            action: action,
            entityType: 'expense',
            entityId: expenseId,
            detailsJson: Value(payload),
            createdAt: Value(recordedAt),
          ),
        );
    await _db
        .into(_db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: _uuid.v4(),
            merchantId: posting.merchantId,
            branchId: Value(posting.branchId),
            entityType: 'expense',
            entityId: expenseId,
            operation: operation,
            payload: payload,
            createdAt: recordedAt,
          ),
        );
  }

  @override
  Future<List<Expense>> getExpenses({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? categoryId,
    int? limit,
  }) async {
    final query = _db.select(_db.expenses).join([
      leftOuterJoin(_db.moneyAccounts, _db.moneyAccounts.id.equalsExp(_db.expenses.moneyAccountId)),
    ]);

    if (merchantId != null) {
      query.where(_db.expenses.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query.where(_db.expenses.branchId.equals(branchId));
    }
    if (categoryId != null) {
      query.where(_db.expenses.categoryId.equals(categoryId));
    }
    if (fromDate != null) {
      query.where(_db.expenses.expenseDate.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query.where(_db.expenses.expenseDate.isSmallerOrEqualValue(toDate));
    }

    query.orderBy([OrderingTerm.desc(_db.expenses.expenseDate)]);

    if (limit != null) {
      query.limit(limit);
    }

    final rows = await query.get();

    return rows.map((row) {
      final expenseEntry = row.readTable(_db.expenses);
      final accountEntry = row.readTableOrNull(_db.moneyAccounts);

      return Expense(
        id: expenseEntry.id,
        merchantId: expenseEntry.merchantId,
        branchId: expenseEntry.branchId,
        moneyAccountId: expenseEntry.moneyAccountId,
        moneyAccountName: accountEntry?.name,
        categoryId: expenseEntry.categoryId,
        categoryName: expenseEntry.categoryName,
        amount: Money(expenseEntry.amount),
        paymentMethod: expenseEntry.paymentMethod,
        recipientName: expenseEntry.recipientName,
        receiptNumber: expenseEntry.receiptNumber,
        notes: expenseEntry.notes,
        expenseDate: expenseEntry.expenseDate,
        createdAt: expenseEntry.createdAt,
      );
    }).toList();
  }

  @override
  Future<Money> getTotalExpenses({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var query = _db.selectOnly(_db.expenses);

    if (merchantId != null) {
      query = query..where(_db.expenses.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query = query..where(_db.expenses.branchId.equals(branchId));
    }
    if (fromDate != null) {
      query = query..where(_db.expenses.expenseDate.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query = query..where(_db.expenses.expenseDate.isSmallerOrEqualValue(toDate));
    }

    final sumColumn = _db.expenses.amount.sum();
    query.addColumns([sumColumn]);

    final result = await query.getSingle();
    final totalMinor = result.read(sumColumn) ?? 0;
    return Money(totalMinor);
  }

  @override
  Future<void> deleteExpense(String id) async {
    final sessionId = _authority.captureSession();
    final request = PostingRequest(
      transactionId: id,
      action: expenseReverseAction,
      payloadHash: sha256
          .convert(utf8.encode(jsonEncode(['expense-reverse-v1', id])))
          .toString(),
      sessionId: sessionId,
    );
    await _db.transaction(() async {
      final posting = await _authority.resolve(request, sessionId);
      final expense =
          await (_db.select(_db.expenses)..where(
                (row) =>
                    row.id.equals(id) &
                    row.merchantId.equals(posting.merchantId) &
                    row.branchId.equals(posting.branchId),
              ))
              .getSingleOrNull();
      if (expense == null) return;
      final shiftId = await _requireAccount(posting, expense.moneyAccountId);
      final now = DateTime.now();
      await _postMovement(
        posting,
        expenseId: id,
        accountId: expense.moneyAccountId,
        signedAmount: expense.amount,
        kind: 'expense_reversal',
        effectiveAt: now,
      );
      await (_db.delete(_db.expenses)..where((row) => row.id.equals(id))).go();
      await _recordEffects(
        posting,
        id,
        action: 'expense_deleted',
        operation: 'delete',
        recordedAt: now,
        details: {
          'id': id,
          'refundedAmount': expense.amount,
          'shiftId': ?shiftId,
        },
      );
      _authority.verifyCurrentSession(posting);
    });
  }
}
