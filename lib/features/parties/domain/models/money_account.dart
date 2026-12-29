import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

/// Categories of liquid money repositories (BR-004).
enum MoneyAccountType {
  cash,
  bank,
  wallet,
  posTerminal;

  String get arabicName {
    switch (this) {
      case MoneyAccountType.cash:
        return 'درج نقدية / كاش';
      case MoneyAccountType.bank:
        return 'حساب بنكي';
      case MoneyAccountType.wallet:
        return 'محفظة إلكترونية (إنستاباي / كاش)';
      case MoneyAccountType.posTerminal:
        return 'ماكينة نقاط بيع';
    }
  }

  String get englishName {
    switch (this) {
      case MoneyAccountType.cash:
        return 'Cash Drawer';
      case MoneyAccountType.bank:
        return 'Bank Account';
      case MoneyAccountType.wallet:
        return 'E-Wallet (InstaPay / Cash)';
      case MoneyAccountType.posTerminal:
        return 'POS Terminal';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static MoneyAccountType fromString(String val) {
    switch (val) {
      case 'bank':
        return MoneyAccountType.bank;
      case 'wallet':
        return MoneyAccountType.wallet;
      case 'pos_terminal':
      case 'posTerminal':
        return MoneyAccountType.posTerminal;
      case 'cash':
      default:
        return MoneyAccountType.cash;
    }
  }

  String toDbString() {
    switch (this) {
      case MoneyAccountType.cash:
        return 'cash';
      case MoneyAccountType.bank:
        return 'bank';
      case MoneyAccountType.wallet:
        return 'wallet';
      case MoneyAccountType.posTerminal:
        return 'pos_terminal';
    }
  }
}

/// Represents a specific financial account or money repository (Cash Drawer, InstaPay, Vodafone Cash, Bank).
class MoneyAccount extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final String name;
  final MoneyAccountType type;
  final Money openingBalance;
  final Money currentBalance;
  final bool isDefault;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  MoneyAccount({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.name,
    this.type = MoneyAccountType.cash,
    Money? openingBalance,
    Money? currentBalance,
    this.isDefault = false,
    this.isActive = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : openingBalance = openingBalance ?? Money.zero(),
        currentBalance = currentBalance ?? openingBalance ?? Money.zero(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  MoneyAccount copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? name,
    MoneyAccountType? type,
    Money? openingBalance,
    Money? currentBalance,
    bool? isDefault,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MoneyAccount(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      name: name ?? this.name,
      type: type ?? this.type,
      openingBalance: openingBalance ?? this.openingBalance,
      currentBalance: currentBalance ?? this.currentBalance,
      isDefault: isDefault ?? this.isDefault,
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
        type,
        openingBalance,
        currentBalance,
        isDefault,
        isActive,
        createdAt,
        updatedAt,
      ];
}
