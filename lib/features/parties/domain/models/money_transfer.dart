import '../../../../core/money/money.dart';

/// Immutable domain entity representing an internal money transfer between accounts.
class MoneyTransfer {
  final String id;
  final String merchantId;
  final String branchId;
  final String fromAccountId;
  final String? fromAccountName;
  final String toAccountId;
  final String? toAccountName;
  final Money amount;
  final String? referenceNumber;
  final String? notes;
  final DateTime createdAt;

  const MoneyTransfer({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.fromAccountId,
    this.fromAccountName,
    required this.toAccountId,
    this.toAccountName,
    required this.amount,
    this.referenceNumber,
    this.notes,
    required this.createdAt,
  });

  MoneyTransfer copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? fromAccountId,
    String? fromAccountName,
    String? toAccountId,
    String? toAccountName,
    Money? amount,
    String? referenceNumber,
    String? notes,
    DateTime? createdAt,
  }) {
    return MoneyTransfer(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      fromAccountId: fromAccountId ?? this.fromAccountId,
      fromAccountName: fromAccountName ?? this.fromAccountName,
      toAccountId: toAccountId ?? this.toAccountId,
      toAccountName: toAccountName ?? this.toAccountName,
      amount: amount ?? this.amount,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
