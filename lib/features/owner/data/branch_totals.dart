import 'package:drift/drift.dart';

import 'digest_metrics.dart';
import '../../../core/database/app_database.dart';
import '../../../core/time/business_time_zone.dart';
import '../../auth/domain/models/app_capability.dart';
import '../../commercial/domain/feature_access.dart';
import '../../sales/domain/services/missed_demand.dart';
import '../../reports/data/repositories/report_repository_impl.dart';
import '../../shifts/domain/repositories/shift_repository.dart';
import '../../sync/domain/models/device_sync_status.dart';

/// A writer reads every total from one consistent transaction. Only the sync
/// service consumes this projection; the staff UI still uses authorized reports.
Future<Map<String, dynamic>?> buildBranchTotals(
  AppDatabase db,
  ShiftRepository shifts,
  DeviceSyncStatus status,
) async {
  final branch =
      await (db.select(db.branches)..where(
            (b) =>
                b.id.equals(status.branchId) &
                b.merchantId.equals(status.merchantId),
          ))
          .getSingleOrNull();
  if (branch == null) return null;
  final day = BusinessTimeZone.dateAt(
    status.serverTime,
    branch.businessTimeZone,
  );
  final reports = ReportRepositoryImpl(db);
  final closing = await reports.getDailyClosingSummary(
    merchantId: status.merchantId,
    branchId: branch.id,
    date: day,
  );
  final debts = await reports.getDebtsAgingReport(
    merchantId: status.merchantId,
    branchId: branch.id,
  );
  final open =
      await (db.select(db.cashShifts)..where(
            (s) =>
                s.merchantId.equals(status.merchantId) &
                s.branchId.equals(branch.id) &
                s.status.equals('open'),
          ))
          .get();
  var cash = 0;
  for (final shift in open) {
    cash += (await shifts.calculateShiftSummary(shift.id))
        .expectedCash
        .minorUnits;
  }
  final sequence =
      await (db.select(db.postingDeviceSequences)..where(
            (s) =>
                s.merchantId.equals(status.merchantId) &
                s.deviceId.equals(status.deviceId) &
                s.writerEpoch.equals(status.writerEpoch),
          ))
          .getSingleOrNull();
  Map<String, String> demandTotals = const {};
  try {
    if (CommercialScope.configured) {
      final scope = await CommercialScope.current(
        ValueFeature.lostSales,
        AppCapability.viewReports,
      );
      if (scope != null &&
          identical(scope.db, db) &&
          scope.merchantId == status.merchantId &&
          scope.branchId == status.branchId) {
        final demand = await MissedDemandService(scope).summary();
        demandTotals = {
          'demand_requests': demand['requests']!.toString(),
          'demand_available': demand['available']!.toString(),
          'demand_recovered_minor': demand['recovered_minor']!.toString(),
        };
      }
    }
  } catch (_) {
    // Optional commercial data must never block financial snapshot publishing.
  }
  final digestTotals = <String, String>{};
  try {
    final scope = await CommercialScope.current(
      ValueFeature.ownerDigest,
      AppCapability.viewOwnerControl,
    );
    if (scope != null &&
        identical(scope.db, db) &&
        scope.merchantId == status.merchantId &&
        scope.branchId == branch.id) {
      await scope.require(ValueFeature.ownerDigest, AppCapability.viewReports);
      final variance = await settledVariance(
        db,
        status.merchantId,
        branch.id,
        day,
        branch.businessTimeZone,
      );
      if (variance != null) {
        digestTotals['digest_variance'] = variance.toString();
      }
      final profit = supportedProfit(closing);
      if (profit != null &&
          await scope.allows(
            ValueFeature.ownerDigest,
            AppCapability.viewProfitReports,
          )) {
        digestTotals['digest_profit'] = profit.toString();
      }
    }
  } catch (_) {
    // A session change or missing optional data must not block core sync.
  }
  return {
    'merchant_id': status.merchantId,
    'branch_id': branch.id,
    'device_id': status.deviceId,
    'writer_epoch': status.writerEpoch,
    'sequence': sequence?.lastSequence ?? 0,
    'business_date': day.toIso8601String().split('T').first,
    'totals': {
      'sales': closing.netSales.minorUnits.toString(),
      'count': closing.salesCount.toString(),
      'collections': closing.netCollections.minorUnits.toString(),
      'expenses': closing.totalExpenses.minorUnits.toString(),
      'receivables': debts.totalCustomerReceivables.minorUnits.toString(),
      'payables': debts.totalSupplierPayables.minorUnits.toString(),
      'cash': cash.toString(),
      'shifts': open.length.toString(),
      ...demandTotals,
      ...digestTotals,
    },
  };
}
