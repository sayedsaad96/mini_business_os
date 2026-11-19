import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

/// Represents a vendor or supplier (factory, importer, wholesale distributor).
class Supplier extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final String name;
  final String? phone;
  final String? address;
  final String? contactPerson;
  final String? notes;
  final Money openingBalance;
  final Money currentBalance;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  Supplier({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.name,
    this.phone,
    this.address,
    this.contactPerson,
    this.notes,
    Money? openingBalance,
    Money? currentBalance,
    this.isActive = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : openingBalance = openingBalance ?? Money.zero(),
        currentBalance = currentBalance ?? openingBalance ?? Money.zero(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// True if merchant owes money to supplier (مستحق للمورد / دائن علينا).
  bool get hasPayable => currentBalance.isPositive;

  /// True if merchant has advance credit with the supplier (رصيد مقدم لنا عند المورد).
  bool get hasAdvanceCredit => currentBalance.isNegative;

  /// True if supplier balance is zero (خالص).
  bool get isSettled => currentBalance.isZero;

  Supplier copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? name,
    String? phone,
    String? address,
    String? contactPerson,
    String? notes,
    Money? openingBalance,
    Money? currentBalance,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Supplier(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      contactPerson: contactPerson ?? this.contactPerson,
      notes: notes ?? this.notes,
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
        name,
        phone,
        address,
        contactPerson,
        notes,
        openingBalance,
        currentBalance,
        isActive,
        createdAt,
        updatedAt,
      ];
}
