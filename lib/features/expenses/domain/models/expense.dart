import '../../../../core/money/money.dart';

/// Immutable domain entity representing an operational expense ("صرفت").
class Expense {
  final String id;
  final String merchantId;
  final String branchId;
  final String moneyAccountId;
  final String? moneyAccountName;
  final String categoryId;
  final String categoryName;
  final Money amount;
  final String paymentMethod;
  final String? recipientName;
  final String? receiptNumber;
  final String? notes;
  final DateTime expenseDate;
  final DateTime createdAt;

  const Expense({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.moneyAccountId,
    this.moneyAccountName,
    required this.categoryId,
    required this.categoryName,
    required this.amount,
    this.paymentMethod = 'cash',
    this.recipientName,
    this.receiptNumber,
    this.notes,
    required this.expenseDate,
    required this.createdAt,
  });

  Expense copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? moneyAccountId,
    String? moneyAccountName,
    String? categoryId,
    String? categoryName,
    Money? amount,
    String? paymentMethod,
    String? recipientName,
    String? receiptNumber,
    String? notes,
    DateTime? expenseDate,
    DateTime? createdAt,
  }) {
    return Expense(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      moneyAccountId: moneyAccountId ?? this.moneyAccountId,
      moneyAccountName: moneyAccountName ?? this.moneyAccountName,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      amount: amount ?? this.amount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      recipientName: recipientName ?? this.recipientName,
      receiptNumber: receiptNumber ?? this.receiptNumber,
      notes: notes ?? this.notes,
      expenseDate: expenseDate ?? this.expenseDate,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
