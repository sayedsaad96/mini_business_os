import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';

enum ValueKind { requests, prices, draft, stock, digest, collections, reviews }

enum OpportunityState { open, snoozed, reviewed }

/// A card identifies one decision, not an amount that can be added to other cards.
class Opportunity {
  const Opportunity({
    required this.source,
    required this.branchId,
    required this.period,
    required this.evidence,
    required this.count,
    required this.updatedAt,
    required this.currency,
    required this.kind,
    required this.capability,
    this.amountMinor,
    this.estimated = false,
    this.state = OpportunityState.open,
    this.urgent = false,
    this.due = false,
  });
  final ValueFeature source;
  final String branchId, period, evidence, currency;
  final DateTime updatedAt;
  final ValueKind kind;
  final AppCapability capability;
  final int count;
  final int? amountMinor;
  final bool estimated, urgent, due;
  final OpportunityState state;
  String get key => '${source.key}/$branchId/$period';
  int get priority => urgent
      ? 0
      : due
      ? 1
      : kind.index + 2;

  OpportunityState statusAt(Map<String, dynamic>? row, DateTime now) {
    if (row == null || row['evidence'] != evidence) {
      return OpportunityState.open;
    }
    if (row['state'] == 'reviewed') {
      return OpportunityState.reviewed;
    }
    final until = DateTime.tryParse('${row['until']}');
    if (row['state'] == 'snoozed' && until != null && now.isBefore(until)) {
      return OpportunityState.snoozed;
    }
    return OpportunityState.open;
  }

  Opportunity withState(OpportunityState status) => Opportunity(
    source: source,
    branchId: branchId,
    period: period,
    evidence: evidence,
    count: count,
    updatedAt: updatedAt,
    currency: currency,
    kind: kind,
    capability: capability,
    amountMinor: amountMinor,
    estimated: estimated,
    urgent: urgent,
    due: due,
    state: status,
  );
}
