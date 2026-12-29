import 'data_freshness.dart';

class BranchPulseSummary {
  final String branchId;
  final String branchName;
  final int salesToday;
  final int? collectionsToday, expensesToday, cashVarianceToday, profitToday;
  final DateTime? businessDate;
  final int salesCountToday;
  final int expectedDrawerCash;
  final int? demandRequests, demandAvailable, demandRecoveredMinor;
  final String businessTimeZone;
  final String? activeCashierName;
  final bool hasActiveShift;
  final int pendingApprovalsCount;
  final DateTime? lastSyncAt;
  final bool isOnline;
  final bool isLocalOnly;
  final DataFreshness? _freshness;

  const BranchPulseSummary({
    required this.branchId,
    required this.branchName,
    required this.salesToday,
    this.collectionsToday,
    this.expensesToday,
    this.cashVarianceToday,
    this.profitToday,
    this.businessDate,
    required this.salesCountToday,
    this.expectedDrawerCash = 0,
    this.demandRequests,
    this.demandAvailable,
    this.demandRecoveredMinor,
    this.businessTimeZone = 'Africa/Cairo',
    this.activeCashierName,
    this.hasActiveShift = false,
    this.pendingApprovalsCount = 0,
    this.lastSyncAt,
    this.isOnline = true,
    this.isLocalOnly = false,
    DataFreshness? freshness,
    // ignore: prefer_initializing_formals
  }) : _freshness = freshness;

  DataFreshness get freshness =>
      _freshness ??
      (isLocalOnly
          ? const DataFreshness.local()
          : !isOnline
          ? DataFreshness.offline(lastSyncedAt: lastSyncAt)
          : DataFreshness(
              lastSyncedAt: lastSyncAt,
              isOnline: true,
              state: DataFreshnessState.live,
            ));

  bool get isStale => freshness.state == DataFreshnessState.stale;
  bool get isIncomplete => freshness.state == DataFreshnessState.incomplete;

  BranchPulseSummary copyWith({
    String? branchId,
    String? branchName,
    int? salesToday,
    int? collectionsToday,
    int? expensesToday,
    int? cashVarianceToday,
    int? profitToday,
    DateTime? businessDate,
    int? salesCountToday,
    int? expectedDrawerCash,
    int? demandRequests,
    int? demandAvailable,
    int? demandRecoveredMinor,
    String? businessTimeZone,
    String? activeCashierName,
    bool? hasActiveShift,
    int? pendingApprovalsCount,
    DateTime? lastSyncAt,
    bool? isOnline,
    bool? isLocalOnly,
    DataFreshness? freshness,
  }) {
    return BranchPulseSummary(
      branchId: branchId ?? this.branchId,
      branchName: branchName ?? this.branchName,
      salesToday: salesToday ?? this.salesToday,
      collectionsToday: collectionsToday ?? this.collectionsToday,
      expensesToday: expensesToday ?? this.expensesToday,
      cashVarianceToday: cashVarianceToday ?? this.cashVarianceToday,
      profitToday: profitToday ?? this.profitToday,
      businessDate: businessDate ?? this.businessDate,
      salesCountToday: salesCountToday ?? this.salesCountToday,
      expectedDrawerCash: expectedDrawerCash ?? this.expectedDrawerCash,
      demandRequests: demandRequests ?? this.demandRequests,
      demandAvailable: demandAvailable ?? this.demandAvailable,
      demandRecoveredMinor: demandRecoveredMinor ?? this.demandRecoveredMinor,
      businessTimeZone: businessTimeZone ?? this.businessTimeZone,
      activeCashierName: activeCashierName ?? this.activeCashierName,
      hasActiveShift: hasActiveShift ?? this.hasActiveShift,
      pendingApprovalsCount:
          pendingApprovalsCount ?? this.pendingApprovalsCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      isOnline: isOnline ?? this.isOnline,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
      freshness: freshness ?? this.freshness,
    );
  }
}
