import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../sales/domain/models/sale_payment.dart';

class PurchasePayment extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final String purchaseId;
  final String moneyAccountId;
  final String? moneyAccountName;
  final Money amount;
  final PaymentMethod paymentMethod;
  final String? referenceNumber;
  final String? notes;
  final DateTime createdAt;

  const PurchasePayment({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.purchaseId,
    required this.moneyAccountId,
    this.moneyAccountName,
    required this.amount,
    required this.paymentMethod,
    this.referenceNumber,
    this.notes,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        purchaseId,
        moneyAccountId,
        moneyAccountName,
        amount,
        paymentMethod,
        referenceNumber,
        notes,
        createdAt,
      ];
}
