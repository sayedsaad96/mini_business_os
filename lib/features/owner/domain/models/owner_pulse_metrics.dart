import 'branch_pulse_summary.dart';
import 'data_freshness.dart';

class OwnerPulseMetrics {
  final int totalSalesToday;
  final int salesCountToday;
  final int totalCollectionsToday;
  final int totalExpensesToday;
  final int totalReceivables;
  final int totalPayables;
  final int totalCashInDrawers;
  final List<BranchPulseSummary> branchSummaries;
  final DataFreshness freshness;

  const OwnerPulseMetrics({
    required this.totalSalesToday,
    required this.salesCountToday,
    required this.totalCollectionsToday,
    required this.totalExpensesToday,
    required this.totalReceivables,
    required this.totalPayables,
    required this.totalCashInDrawers,
    required this.branchSummaries,
    required this.freshness,
  });

  factory OwnerPulseMetrics.empty() {
    return const OwnerPulseMetrics(
      totalSalesToday: 0,
      salesCountToday: 0,
      totalCollectionsToday: 0,
      totalExpensesToday: 0,
      totalReceivables: 0,
      totalPayables: 0,
      totalCashInDrawers: 0,
      branchSummaries: [],
      freshness: DataFreshness(),
    );
  }

  bool get hasStaleOrIncompleteBranches =>
      branchSummaries.any((b) => b.isStale || b.isIncomplete);

  List<String> get staleBranchNames => branchSummaries
      .where((b) => b.isStale || b.isIncomplete)
      .map((b) => b.branchName)
      .toList();

  OwnerPulseMetrics copyWith({
    int? totalSalesToday,
    int? salesCountToday,
    int? totalCollectionsToday,
    int? totalExpensesToday,
    int? totalReceivables,
    int? totalPayables,
    int? totalCashInDrawers,
    List<BranchPulseSummary>? branchSummaries,
    DataFreshness? freshness,
  }) {
    return OwnerPulseMetrics(
      totalSalesToday: totalSalesToday ?? this.totalSalesToday,
      salesCountToday: salesCountToday ?? this.salesCountToday,
      totalCollectionsToday: totalCollectionsToday ?? this.totalCollectionsToday,
      totalExpensesToday: totalExpensesToday ?? this.totalExpensesToday,
      totalReceivables: totalReceivables ?? this.totalReceivables,
      totalPayables: totalPayables ?? this.totalPayables,
      totalCashInDrawers: totalCashInDrawers ?? this.totalCashInDrawers,
      branchSummaries: branchSummaries ?? this.branchSummaries,
      freshness: freshness ?? this.freshness,
    );
  }
}
