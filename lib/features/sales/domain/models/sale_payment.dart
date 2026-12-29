import '../../../../core/money/money.dart';

enum PaymentMethod {
  cash('نقداً (كاش)', 'Cash'),
  instapay('إنستاباي', 'InstaPay'),
  wallet('محفظة إلكترونية (كاش)', 'E-Wallet'),
  card('بطاقة بنكية / فيزا', 'Bank Card'),
  bankTransfer('تحويل بنكي', 'Bank Transfer'),
  cheque('شيك بنكي', 'Bank Cheque'),
  other('طريقة أخرى', 'Other');

  final String arabicName;
  final String englishName;
  const PaymentMethod(this.arabicName, this.englishName);

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static PaymentMethod fromString(String value) {
    switch (value) {
      case 'instapay':
        return PaymentMethod.instapay;
      case 'wallet':
        return PaymentMethod.wallet;
      case 'card':
        return PaymentMethod.card;
      case 'bank_transfer':
        return PaymentMethod.bankTransfer;
      case 'cheque':
        return PaymentMethod.cheque;
      case 'other':
        return PaymentMethod.other;
      case 'cash':
      default:
        return PaymentMethod.cash;
    }
  }

  String toDbString() {
    switch (this) {
      case PaymentMethod.cash:
        return 'cash';
      case PaymentMethod.instapay:
        return 'instapay';
      case PaymentMethod.wallet:
        return 'wallet';
      case PaymentMethod.card:
        return 'card';
      case PaymentMethod.bankTransfer:
        return 'bank_transfer';
      case PaymentMethod.cheque:
        return 'cheque';
      case PaymentMethod.other:
        return 'other';
    }
  }
}

class SalePayment {
  final String id;
  final String merchantId;
  final String branchId;
  final String saleId;
  final String moneyAccountId;
  final String? moneyAccountName;
  final Money amount;
  final PaymentMethod paymentMethod;
  final String? referenceNumber;
  final String? notes;
  final DateTime createdAt;

  const SalePayment({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.saleId,
    required this.moneyAccountId,
    this.moneyAccountName,
    required this.amount,
    required this.paymentMethod,
    this.referenceNumber,
    this.notes,
    required this.createdAt,
  });
}
