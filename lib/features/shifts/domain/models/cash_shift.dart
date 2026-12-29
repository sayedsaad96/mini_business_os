import '../../../../core/money/money.dart';

enum ShiftStatus {
  open,
  closed,
  closePendingApproval;

  String toDbString() => this == ShiftStatus.closePendingApproval
      ? 'close_pending_approval'
      : name;

  static ShiftStatus fromDbString(String val) {
    if (val == 'close_pending_approval') {
      return ShiftStatus.closePendingApproval;
    }
    return ShiftStatus.values.firstWhere(
      (s) => s.name == val,
      orElse: () => ShiftStatus.open,
    );
  }

  String get arabicName {
    switch (this) {
      case ShiftStatus.open:
        return 'مفتوحة (جارية)';
      case ShiftStatus.closePendingApproval:
        return 'بانتظار الموافقة';
      case ShiftStatus.closed:
        return 'مقفلة';
    }
  }

  String get englishName {
    switch (this) {
      case ShiftStatus.open:
        return 'Open (Active)';
      case ShiftStatus.closePendingApproval:
        return 'Pending Approval';
      case ShiftStatus.closed:
        return 'Closed';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

/// Immutable domain entity representing a Cash Drawer Shift (وردية الخزينة).
class CashShift {
  final String id;
  final String merchantId;
  final String branchId;
  final String? userId;
  final String? deviceId;
  final int shiftNumber;
  final DateTime openedAt;
  final Money openingCash;
  final DateTime? closedAt;
  final Money? expectedCash;
  final Money? actualCash;
  final Money? variance;
  final ShiftStatus status;
  final String? closingNotes;
  final DateTime createdAt;

  const CashShift({
    required this.id,
    required this.merchantId,
    required this.branchId,
    this.userId,
    this.deviceId,
    required this.shiftNumber,
    required this.openedAt,
    required this.openingCash,
    this.closedAt,
    this.expectedCash,
    this.actualCash,
    this.variance,
    this.status = ShiftStatus.open,
    this.closingNotes,
    required this.createdAt,
  });

  bool get isOpen => status == ShiftStatus.open;
  bool get isClosed => status == ShiftStatus.closed;

  /// Returns true if actual cash matches expected cash exactly (zero variance).
  bool get isBalanced => variance == null || variance! == Money.zero();

  /// Returns true if there is a cash deficit (عجز).
  bool get hasDeficit => variance != null && variance! < Money.zero();

  /// Returns true if there is a cash surplus (زيادة).
  bool get hasSurplus => variance != null && variance! > Money.zero();

  CashShift copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? userId,
    String? deviceId,
    int? shiftNumber,
    DateTime? openedAt,
    Money? openingCash,
    DateTime? closedAt,
    Money? expectedCash,
    Money? actualCash,
    Money? variance,
    ShiftStatus? status,
    String? closingNotes,
    DateTime? createdAt,
  }) {
    return CashShift(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      userId: userId ?? this.userId,
      deviceId: deviceId ?? this.deviceId,
      shiftNumber: shiftNumber ?? this.shiftNumber,
      openedAt: openedAt ?? this.openedAt,
      openingCash: openingCash ?? this.openingCash,
      closedAt: closedAt ?? this.closedAt,
      expectedCash: expectedCash ?? this.expectedCash,
      actualCash: actualCash ?? this.actualCash,
      variance: variance ?? this.variance,
      status: status ?? this.status,
      closingNotes: closingNotes ?? this.closingNotes,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
