class BranchPulseSummary {
  final String branchId;
  final String branchName;
  final int salesToday;
  final int salesCountToday;
  final String? activeCashierName;
  final bool hasActiveShift;
  final int pendingApprovalsCount;
  final DateTime? lastSyncAt;
  final bool isOnline;
  final bool isLocalOnly;

  const BranchPulseSummary({
    required this.branchId,
    required this.branchName,
    required this.salesToday,
    required this.salesCountToday,
    this.activeCashierName,
    this.hasActiveShift = false,
    this.pendingApprovalsCount = 0,
    this.lastSyncAt,
    this.isOnline = true,
    this.isLocalOnly = false,
  });

  BranchPulseSummary copyWith({
    String? branchId,
    String? branchName,
    int? salesToday,
    int? salesCountToday,
    String? activeCashierName,
    bool? hasActiveShift,
    int? pendingApprovalsCount,
    DateTime? lastSyncAt,
    bool? isOnline,
    bool? isLocalOnly,
  }) {
    return BranchPulseSummary(
      branchId: branchId ?? this.branchId,
      branchName: branchName ?? this.branchName,
      salesToday: salesToday ?? this.salesToday,
      salesCountToday: salesCountToday ?? this.salesCountToday,
      activeCashierName: activeCashierName ?? this.activeCashierName,
      hasActiveShift: hasActiveShift ?? this.hasActiveShift,
      pendingApprovalsCount:
          pendingApprovalsCount ?? this.pendingApprovalsCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      isOnline: isOnline ?? this.isOnline,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
    );
  }
}
