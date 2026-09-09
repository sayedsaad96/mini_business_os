import '../../../../core/money/money.dart';
import 'return_enums.dart';
import 'return_item_record.dart';

class ReturnRecord {
  final String id;
  final String merchantId;
  final String branchId;
  final String returnNumber;
  final ReturnType returnType;
  final String? sourceInvoiceId;
  final String? sourceInvoiceNumber;
  final String? partyId;
  final String? partyName;
  final Money subtotal;
  final Money taxAmount;
  final Money totalAmount;
  final RefundMethod refundMethod;
  final String? moneyAccountId;
  final ReturnCondition condition;
  final String? notes;
  final String? exchangeInvoiceId;
  final DateTime createdAt;
  final List<ReturnItemRecord> items;

  const ReturnRecord({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.returnNumber,
    required this.returnType,
    this.sourceInvoiceId,
    this.sourceInvoiceNumber,
    this.partyId,
    this.partyName,
    required this.subtotal,
    this.taxAmount = const Money(0),
    required this.totalAmount,
    required this.refundMethod,
    this.moneyAccountId,
    this.condition = ReturnCondition.resaleable,
    this.notes,
    this.exchangeInvoiceId,
    required this.createdAt,
    this.items = const [],
  });

  ReturnRecord copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? returnNumber,
    ReturnType? returnType,
    String? sourceInvoiceId,
    String? sourceInvoiceNumber,
    String? partyId,
    String? partyName,
    Money? subtotal,
    Money? taxAmount,
    Money? totalAmount,
    RefundMethod? refundMethod,
    String? moneyAccountId,
    ReturnCondition? condition,
    String? notes,
    String? exchangeInvoiceId,
    DateTime? createdAt,
    List<ReturnItemRecord>? items,
  }) {
    return ReturnRecord(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      returnNumber: returnNumber ?? this.returnNumber,
      returnType: returnType ?? this.returnType,
      sourceInvoiceId: sourceInvoiceId ?? this.sourceInvoiceId,
      sourceInvoiceNumber: sourceInvoiceNumber ?? this.sourceInvoiceNumber,
      partyId: partyId ?? this.partyId,
      partyName: partyName ?? this.partyName,
      subtotal: subtotal ?? this.subtotal,
      taxAmount: taxAmount ?? this.taxAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      refundMethod: refundMethod ?? this.refundMethod,
      moneyAccountId: moneyAccountId ?? this.moneyAccountId,
      condition: condition ?? this.condition,
      notes: notes ?? this.notes,
      exchangeInvoiceId: exchangeInvoiceId ?? this.exchangeInvoiceId,
      createdAt: createdAt ?? this.createdAt,
      items: items ?? this.items,
    );
  }
}
