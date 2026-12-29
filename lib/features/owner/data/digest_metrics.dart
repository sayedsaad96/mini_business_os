import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/time/business_time_zone.dart';
import '../../reports/domain/models/daily_closing_summary.dart';

/// Drawer differences belong to the day of settlement. Do not substitute
/// expected drawer cash, or count shifts still open at midnight.
Future<int?> settledVariance(
  AppDatabase db,
  String merchant,
  String branch,
  DateTime day,
  String zone,
) async {
  final start = BusinessTimeZone.startOfDay(day, zone);
  final end = BusinessTimeZone.startOfDay(
    DateTime.utc(day.year, day.month, day.day + 1),
    zone,
  );
  final rows =
      await (db.select(db.cashShifts)..where(
            (s) =>
                s.merchantId.equals(merchant) &
                s.branchId.equals(branch) &
                s.status.equals('closed') &
                s.closedAt.isBiggerOrEqualValue(start) &
                s.closedAt.isSmallerThanValue(end),
          ))
          .get();
  if (rows.isEmpty || rows.any((r) => r.variance == null)) {
    return null;
  }
  return rows.fold<int>(0, (sum, r) => sum + r.variance!);
}

int? supportedProfit(DailyClosingSummary day) {
  if (day.hasEstimatedCosts ||
      day.salesCount == 0 ||
      day.estimatedCostOfGoods.minorUnits <= 0) {
    return null;
  }
  return day.netProfitAfterExpenses.minorUnits;
}
