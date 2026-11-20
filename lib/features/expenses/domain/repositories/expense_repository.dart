import '../../../../core/money/money.dart';
import '../models/expense.dart';

/// Contract for recording, querying, and aggregating operational expenses ("صرفت").
abstract class ExpenseRepository {
  /// Atomically records an expense, deducts amount from target money account, and records audit log.
  Future<void> recordExpense(Expense expense, {String? approvalId});

  /// Retrieves list of expenses filtered by date range and optional category.
  Future<List<Expense>> getExpenses({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? categoryId,
    int? limit,
  });

  /// Computes total expenses for the given date range and scope.
  Future<Money> getTotalExpenses({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
  });

  /// Soft or hard delete of an expense (reverses money account deduction).
  Future<void> deleteExpense(String id);
}
