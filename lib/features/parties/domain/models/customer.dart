import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

/// Represents a customer (client, atelier, tailor workshop) in the system.
class Customer extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final bool isWalkIn;
  final String name;
  final String? phone;
  final String? address;
  final String? notes;
  final Money? creditLimit;
  final Money openingBalance;
  final Money currentBalance;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  Customer({
    required this.id,
    required this.merchantId,
    this.branchId,
    this.isWalkIn = false,
    required this.name,
    this.phone,
    this.address,
    this.notes,
    this.creditLimit,
    Money? openingBalance,
    Money? currentBalance,
    this.isActive = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : openingBalance = openingBalance ?? Money.zero(),
        currentBalance = currentBalance ?? openingBalance ?? Money.zero(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// True if customer owes money to the merchant (مدين / عليه مبالغ).
  bool get isDebtor => currentBalance.isPositive;

  /// True if merchant owes customer money, e.g. advance deposit (دائن / له رصيد مسبق).
  bool get isCreditor => currentBalance.isNegative;

  /// True if balance is zero (خالص).
  bool get isSettled => currentBalance.isZero;

  /// True if current outstanding debt exceeds the allowed credit ceiling.
  bool get isCreditLimitExceeded => creditLimit != null && currentBalance > creditLimit!;

  Customer copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    bool? isWalkIn,
    String? name,
    String? phone,
    String? address,
    String? notes,
    Money? creditLimit,
    Money? openingBalance,
    Money? currentBalance,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Customer(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      isWalkIn: isWalkIn ?? this.isWalkIn,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      notes: notes ?? this.notes,
      creditLimit: creditLimit ?? this.creditLimit,
      openingBalance: openingBalance ?? this.openingBalance,
      currentBalance: currentBalance ?? this.currentBalance,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        isWalkIn,
        name,
        phone,
        address,
        notes,
        creditLimit,
        openingBalance,
        currentBalance,
        isActive,
        createdAt,
        updatedAt,
      ];
}
