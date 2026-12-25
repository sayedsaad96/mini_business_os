enum DecisionCategory {
  discountOverride,
  creditLimitOverride,
  largeExpense,
  unusualReturn,
  shiftVariance,
}

enum DecisionStatus {
  pending,
  approved,
  rejected,
  expired,
  cancelled,
  consumed,
}

class DecisionItem {
  final String id;
  final String branchId;
  final String branchName;
  final String requesterId;
  final String requesterName;
  final DecisionCategory category;
  final String title;
  final String description;
  final int requestedValue; // minor units
  final int thresholdLimit; // minor units allowed without approval
  final double? percentage;
  final DateTime createdAt;
  final DecisionStatus status;
  final String? resolutionNote;
  final String? resolvedBy;
  final DateTime? resolvedAt;
  final String? transactionId;
  final String? payloadHash;
  final String? policyVersion;
  final DateTime? expiresAt;
  final String? reviewerDeviceId;
  final bool isEmergencyOverride;
  final DateTime? consumedAt;

  const DecisionItem({
    required this.id,
    required this.branchId,
    required this.branchName,
    required this.requesterId,
    required this.requesterName,
    required this.category,
    required this.title,
    required this.description,
    required this.requestedValue,
    required this.thresholdLimit,
    this.percentage,
    required this.createdAt,
    this.status = DecisionStatus.pending,
    this.resolutionNote,
    this.resolvedBy,
    this.resolvedAt,
    this.transactionId,
    this.payloadHash,
    this.policyVersion,
    this.expiresAt,
    this.reviewerDeviceId,
    this.isEmergencyOverride = false,
    this.consumedAt,
  });

  /// Evaluates whether this item exceeds routine thresholds and warrants Owner PIN confirmation.
  bool get isSensitive =>
      requiresOwnerPin(category, requestedValue, percentage: percentage);

  static bool requiresOwnerPin(
    DecisionCategory category,
    int requestedValue, {
    double? percentage,
  }) {
    switch (category) {
      case DecisionCategory.discountOverride:
        final highPercentage = percentage != null && percentage > 15.0;
        final highAmount = requestedValue > 20000; // > 200.00 EGP
        return highPercentage || highAmount;
      case DecisionCategory.creditLimitOverride:
        return requestedValue > 300000; // > 3,000.00 EGP
      case DecisionCategory.largeExpense:
        return requestedValue > 100000; // > 1,000.00 EGP
      case DecisionCategory.unusualReturn:
        return requestedValue > 150000; // > 1,500.00 EGP
      case DecisionCategory.shiftVariance:
        return requestedValue.abs() > 50000; // > 500.00 EGP
    }
  }

  DecisionItem copyWith({
    String? id,
    String? branchId,
    String? branchName,
    String? requesterId,
    String? requesterName,
    DecisionCategory? category,
    String? title,
    String? description,
    int? requestedValue,
    int? thresholdLimit,
    double? percentage,
    DateTime? createdAt,
    DecisionStatus? status,
    String? resolutionNote,
    String? resolvedBy,
    DateTime? resolvedAt,
    String? transactionId,
    String? payloadHash,
    String? policyVersion,
    DateTime? expiresAt,
    String? reviewerDeviceId,
    bool? isEmergencyOverride,
    DateTime? consumedAt,
  }) {
    return DecisionItem(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      branchName: branchName ?? this.branchName,
      requesterId: requesterId ?? this.requesterId,
      requesterName: requesterName ?? this.requesterName,
      category: category ?? this.category,
      title: title ?? this.title,
      description: description ?? this.description,
      requestedValue: requestedValue ?? this.requestedValue,
      thresholdLimit: thresholdLimit ?? this.thresholdLimit,
      percentage: percentage ?? this.percentage,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      resolutionNote: resolutionNote ?? this.resolutionNote,
      resolvedBy: resolvedBy ?? this.resolvedBy,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      transactionId: transactionId ?? this.transactionId,
      payloadHash: payloadHash ?? this.payloadHash,
      policyVersion: policyVersion ?? this.policyVersion,
      expiresAt: expiresAt ?? this.expiresAt,
      reviewerDeviceId: reviewerDeviceId ?? this.reviewerDeviceId,
      isEmergencyOverride: isEmergencyOverride ?? this.isEmergencyOverride,
      consumedAt: consumedAt ?? this.consumedAt,
    );
  }
}
