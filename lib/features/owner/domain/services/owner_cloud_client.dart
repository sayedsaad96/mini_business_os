import '../../../../core/l10n/app_locale_state.dart';

/// Server-side contract for owner Decision Inbox v2 and multi-branch Owner
/// Pulse read models.
///
/// Writers create and consume decision requests on `/sync/decisions*`; owner
/// devices list, resolve, and inspect pulse freshness on `/owner/*`.
abstract interface class OwnerCloudClient {
  /// Whether the authenticated gateway session advertised `owner_decisions_v1`.
  bool get supportsOwnerDecisions;

  /// Whether the authenticated gateway session advertised `owner_pulse_v1`.
  bool get supportsOwnerPulse;

  Future<Map<String, dynamic>> createDecisionRequest({
    required String requestedBy,
    required String actionType,
    String? targetEntityId,
    String? targetDescription,
    required int requestedValue,
    required int policyLimit,
    required String transactionId,
    int revisionNumber = 1,
    required String payloadHash,
    required String policyVersion,
    DateTime? expiresAt,
  });

  Future<List<Map<String, dynamic>>> fetchDecisions({
    String? branchId,
    String? status,
    int limit = 50,
  });

  Future<Map<String, dynamic>> resolveDecision({
    required String requestId,
    required String decision,
    required String reviewerId,
    String? note,
    bool emergencyOverride = false,
  });

  Future<Map<String, dynamic>> consumeDecision({
    required String requestId,
    required String transactionId,
    required String payloadHash,
    required String policyVersion,
  });

  Future<OwnerCloudPulse?> fetchOwnerPulse({String? branchId});
}

class OwnerCloudBranchFreshness {
  const OwnerCloudBranchFreshness({
    required this.branchId,
    required this.branchName,
    required this.businessTimeZone,
    this.lastAckAt,
    required this.lastSequence,
    this.totals,
    this.publishedAt,
    this.businessDate,
    required this.pendingApprovalsCount,
    required this.serverTime,
  });

  final String branchId;
  final String branchName;
  final String businessTimeZone;
  final DateTime? lastAckAt;
  final int lastSequence;
  final int pendingApprovalsCount;
  final Map<String, int>? totals;
  final DateTime? publishedAt, businessDate;
  final DateTime serverTime;

  factory OwnerCloudBranchFreshness.fromJson(Map<String, dynamic> json) {
    final rawAck = json['last_ack_at'];
    final rawServer = json['server_time'];
    final raw = json['totals'];
    const keys = [
      'sales',
      'count',
      'collections',
      'expenses',
      'cash',
      'receivables',
      'payables',
      'shifts',
    ];
    final values = <String, int>{};
    if (raw is Map) {
      for (final key in keys) {
        final value = int.tryParse(raw[key].toString());
        if (value != null) values[key] = value;
      }
    }
    final complete = values.length == keys.length;
    const optional = [
      'demand_requests',
      'demand_available',
      'demand_recovered_minor',
    ];
    if (complete && raw is Map) {
      final extra = <String, int>{};
      for (final key in optional) {
        final value = int.tryParse(raw[key].toString());
        if (value != null && value >= 0) extra[key] = value;
      }
      if (extra.length == optional.length) values.addAll(extra);
    }
    if (complete && raw is Map) {
      for (final key in const ['digest_variance', 'digest_profit']) {
        final value = int.tryParse(raw[key].toString());
        if (value != null) values[key] = value;
      }
    }
    final date = json['business_date'];
    final day = date is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)
        ? DateTime.tryParse('${date}T00:00:00Z')
        : null;
    return OwnerCloudBranchFreshness(
      businessDate:
          day != null && day.toIso8601String().split('T').first == date
          ? day
          : null,
      totals: complete ? values : null,
      publishedAt: DateTime.tryParse(json['published_at'].toString())?.toUtc(),
      branchId: json['branch_id'] as String,
      branchName: json['branch_name'] as String? ?? l10n('الفرع', 'Branch'),
      businessTimeZone: json['business_time_zone'] as String? ?? 'Africa/Cairo',
      lastAckAt: rawAck is String ? DateTime.tryParse(rawAck)?.toUtc() : null,
      lastSequence: (json['last_sequence'] as num?)?.toInt() ?? 0,
      pendingApprovalsCount:
          (json['pending_approvals_count'] as num?)?.toInt() ?? 0,
      serverTime:
          (rawServer is String
              ? DateTime.tryParse(rawServer)?.toUtc()
              : null) ??
          DateTime.now().toUtc(),
    );
  }
}

class OwnerCloudPulse {
  const OwnerCloudPulse({
    required this.merchantId,
    required this.serverTime,
    required this.branches,
  });

  final String merchantId;
  final DateTime serverTime;
  final List<OwnerCloudBranchFreshness> branches;

  factory OwnerCloudPulse.fromJson(Map<String, dynamic> json) {
    final rawBranches = json['branches'];
    final list = rawBranches is List
        ? rawBranches
              .map(
                (entry) => OwnerCloudBranchFreshness.fromJson(
                  Map<String, dynamic>.from(entry as Map),
                ),
              )
              .toList()
        : const <OwnerCloudBranchFreshness>[];
    final rawServer = json['server_time'];
    return OwnerCloudPulse(
      merchantId: json['merchant_id'] as String? ?? '',
      serverTime:
          (rawServer is String
              ? DateTime.tryParse(rawServer)?.toUtc()
              : null) ??
          DateTime.now().toUtc(),
      branches: list,
    );
  }
}
