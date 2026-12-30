import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../inventory/domain/models/stock_movement.dart';

class StockMovementSummary extends Equatable {
  const StockMovementSummary({
    required this.movementType,
    required this.count,
    required this.totalQuantity,
    required this.totalValue,
    this.unitName,
  });

  final String movementType;
  final int count;
  final Quantity totalQuantity;
  final Money totalValue;
  final String? unitName;

  String get quantityLabel => totalQuantity.formatEnglish(unitName: unitName ?? '');

  String _movementLabel(bool english) {
    final type = StockMovementType.fromString(movementType);
    return type.toDbString() == movementType
        ? type.localizedName(english)
        : movementType;
  }

  String get arabicLabel => switch (movementType) {
    'sale' => 'مبيعات',
    'purchase' => 'مشتريات',
    'sale_return' => 'مرتجع مبيعات',
    'purchase_return' => 'مرتجع مشتريات',
    'opening' => 'رصيد افتتاحي',
    'adjustment' => 'تسوية مخزون',
    'damaged' || 'damage' => 'تالف',
    'stock_count' => 'جرد فعلي',
    'cancellation' => 'إلغاء فاتورة',
    _ => _movementLabel(false),
  };

  String get englishLabel => switch (movementType) {
    'sale' => 'Sales',
    'purchase' => 'Purchases',
    'sale_return' => 'Sales Return',
    'purchase_return' => 'Purchase Return',
    'opening' => 'Opening Balance',
    'adjustment' => 'Stock Adjustment',
    'damaged' || 'damage' => 'Damaged',
    'stock_count' => 'Stock Count',
    'cancellation' => 'Cancellation',
    _ => _movementLabel(true),
  };

  String localizedLabel(bool isEnglish) => isEnglish ? englishLabel : arabicLabel;

  @override
  List<Object?> get props => [movementType, count, totalQuantity, totalValue, unitName];
}

class AccountBalanceSnapshot extends Equatable {
  const AccountBalanceSnapshot({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
  });

  final String id;
  final String name;
  final String type;
  final Money balance;

  String get arabicType => switch (type) {
    'cash' => 'نقدية / درج',
    'bank' => 'حساب بنكي',
    'wallet' => 'محفظة إلكترونية',
    'instapay' => 'إنستاباي',
    _ => type,
  };

  String get englishType => switch (type) {
    'cash' => 'Cash / Drawer',
    'bank' => 'Bank Account',
    'wallet' => 'E-Wallet',
    'instapay' => 'InstaPay',
    _ => type,
  };

  String localizedType(bool isEnglish) => isEnglish ? englishType : arabicType;

  @override
  List<Object?> get props => [id, name, type, balance];
}

class ChequeStatusSummary extends Equatable {
  const ChequeStatusSummary({
    required this.status,
    required this.count,
    required this.totalAmount,
  });

  final String status;
  final int count;
  final Money totalAmount;

  String get arabicStatus => switch (status) {
    'pending' => 'قيد الانتظار',
    'cleared' => 'تم الصرف / التحصيل',
    'reversed' => 'مرتجع / معكوس',
    'cancelled' => 'ملغى',
    _ => status,
  };

  String get englishStatus => switch (status) {
    'pending' => 'Pending',
    'cleared' => 'Cleared',
    'reversed' => 'Reversed',
    'cancelled' => 'Cancelled',
    _ => status,
  };

  String localizedStatus(bool isEnglish) =>
      isEnglish ? englishStatus : arabicStatus;

  @override
  List<Object?> get props => [status, count, totalAmount];
}

class OperationsActivityReport extends Equatable {
  const OperationsActivityReport({
    required this.startDate,
    required this.endDate,
    this.businessTimeZoneId,
    required this.stockMovements,
    required this.stockCountsCount,
    required this.damagedCount,
    required this.adjustmentsCount,
    required this.accounts,
    required this.cheques,
    required this.openShiftsCount,
    required this.closedShiftsCount,
    required this.totalShiftVariance,
    required this.pendingApprovalsCount,
    required this.approvedApprovalsCount,
    required this.rejectedApprovalsCount,
  });

  factory OperationsActivityReport.empty({
    required DateTime startDate,
    required DateTime endDate,
  }) => OperationsActivityReport(
    startDate: startDate,
    endDate: endDate,
    stockMovements: const [],
    stockCountsCount: 0,
    damagedCount: 0,
    adjustmentsCount: 0,
    accounts: const [],
    cheques: const [],
    openShiftsCount: 0,
    closedShiftsCount: 0,
    totalShiftVariance: Money.zero(),
    pendingApprovalsCount: 0,
    approvedApprovalsCount: 0,
    rejectedApprovalsCount: 0,
  );

  final DateTime startDate;
  final DateTime endDate;
  final String? businessTimeZoneId;
  final List<StockMovementSummary> stockMovements;
  final int stockCountsCount;
  final int damagedCount;
  final int adjustmentsCount;
  final List<AccountBalanceSnapshot> accounts;
  final List<ChequeStatusSummary> cheques;
  final int openShiftsCount;
  final int closedShiftsCount;
  final Money totalShiftVariance;
  final int pendingApprovalsCount;
  final int approvedApprovalsCount;
  final int rejectedApprovalsCount;

  @override
  List<Object?> get props => [
    startDate,
    endDate,
    businessTimeZoneId,
    stockMovements,
    stockCountsCount,
    damagedCount,
    adjustmentsCount,
    accounts,
    cheques,
    openShiftsCount,
    closedShiftsCount,
    totalShiftVariance,
    pendingApprovalsCount,
    approvedApprovalsCount,
    rejectedApprovalsCount,
  ];
}
