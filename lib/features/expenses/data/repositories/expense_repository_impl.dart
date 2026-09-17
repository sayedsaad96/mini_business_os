import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/expense.dart';
import '../../domain/repositories/expense_repository.dart';

class ExpenseRepositoryImpl implements ExpenseRepository {
  final AppDatabase _db;
  final Uuid _uuid;

  ExpenseRepositoryImpl(this._db, [Uuid? uuid]) : _uuid = uuid ?? const Uuid();

  @override
  Future<void> recordExpense(Expense expense) async {
    await _db.transaction(() async {
      // 1. Insert into expenses table
      await _db.into(_db.expenses).insert(
            ExpensesCompanion.insert(
              id: expense.id,
              merchantId: expense.merchantId,
              branchId: expense.branchId,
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

      // 2. Deduct expense amount from targeted money account
      final account = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(expense.moneyAccountId))).getSingle();
      final newBalance = account.currentBalance - expense.amount.minorUnits;

      await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(expense.moneyAccountId))).write(
        MoneyAccountsCompanion(
          currentBalance: Value(newBalance),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // 3. Log into audit logs
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: expense.merchantId,
              branchId: Value(expense.branchId),
              userId: const Value('system'),
              action: 'expense_recorded',
              entityType: 'expense',
              entityId: expense.id,
              detailsJson: Value(
                '{"category":"${expense.categoryName}","amount":${expense.amount.minorUnits},"account":"${expense.moneyAccountId}"}',
              ),
            ),
          );

      // 4. Enqueue into sync outbox
      await _db.into(_db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: _uuid.v4(),
              merchantId: expense.merchantId,
              branchId: Value(expense.branchId),
              entityType: 'expense',
              entityId: expense.id,
              operation: 'insert',
              payload: '{"id":"${expense.id}","amount":${expense.amount.minorUnits},"category":"${expense.categoryName}","date":"${expense.expenseDate.toIso8601String()}"}',
              createdAt: expense.createdAt,
            ),
          );
    });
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
    await _db.transaction(() async {
      final expense = await (_db.select(_db.expenses)..where((e) => e.id.equals(id))).getSingleOrNull();
      if (expense == null) return;

      // Refund the money account
      final account = await (_db.select(_db.moneyAccounts)..where((m) => m.id.equals(expense.moneyAccountId))).getSingleOrNull();
      if (account != null) {
        await (_db.update(_db.moneyAccounts)..where((m) => m.id.equals(account.id))).write(
          MoneyAccountsCompanion(
            currentBalance: Value(account.currentBalance + expense.amount),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      await (_db.delete(_db.expenses)..where((e) => e.id.equals(id))).go();

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: expense.merchantId,
              branchId: Value(expense.branchId),
              userId: const Value('system'),
              action: 'expense_deleted',
              entityType: 'expense',
              entityId: id,
              detailsJson: Value('{"refundedAmount":${expense.amount}}'),
            ),
          );
    });
  }
}
