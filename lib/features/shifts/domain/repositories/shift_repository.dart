import '../../../../core/money/money.dart';
import '../models/cash_shift.dart';
import '../models/shift_summary.dart';

/// Contract for managing cash drawer shifts and physical reconciliation.
abstract class ShiftRepository {
  /// Returns the currently active (open) shift for the specified branch, if any.
  Future<CashShift?> getActiveShift(String branchId);

  /// Opens a new cash drawer shift with specified opening cash balance.
  Future<CashShift> openShift({
    required String merchantId,
    required String branchId,
    String? userId,
    String? deviceId,
    required Money openingCash,
  });

  /// Computes the real-time financial breakdown (sales, collections, disbursements, expenses, transfers) for the shift.
  Future<ShiftSummary> calculateShiftSummary(String shiftId);

  /// Closes an active shift with physical cash count, computes variance, and logs reconciliation.
  Future<CashShift> closeShift({
    required String shiftId,
    required Money actualCash,
    String? closingNotes,
    String? approvalId,
    String? sessionId,
  });

  /// Retrieves past shifts history for the branch.
  Future<List<CashShift>> getShiftsHistory({
    required String branchId,
    int limit = 20,
  });
}
