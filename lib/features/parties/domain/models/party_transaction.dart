import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

/// Distinguishes the commercial party role.
enum PartyType {
  customer,
  supplier;

  String get arabicName => this == PartyType.customer ? 'عميل' : 'مورد';

  String get englishName => this == PartyType.customer ? 'Customer' : 'Supplier';

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static PartyType fromString(String val) {
    return val == 'supplier' ? PartyType.supplier : PartyType.customer;
  }

  String toDbString() => this == PartyType.supplier ? 'supplier' : 'customer';
}

/// The nature of commercial movement affecting the party's ledger.
enum PartyTransactionType {
  openingBalance,
  invoice,
  invoiceSettlement,
  paymentCollection,
  paymentSettlement,
  chequeReversal,
  adjustment,
  returnTransaction;

  String get arabicName {
    switch (this) {
      case PartyTransactionType.openingBalance:
        return 'رصيد افتتاحي';
      case PartyTransactionType.invoice:
        return 'فاتورة';
      case PartyTransactionType.invoiceSettlement:
        return 'تسوية عند إصدار الفاتورة';
      case PartyTransactionType.paymentCollection:
        return 'سند قبض / تحصيل';
      case PartyTransactionType.paymentSettlement:
        return 'سند دفع / سداد';
      case PartyTransactionType.chequeReversal:
        return 'عكس تصفية شيك';
      case PartyTransactionType.adjustment:
        return 'تسوية حساب';
      case PartyTransactionType.returnTransaction:
        return 'فاتورة مرتجع';
    }
  }

  String get englishName {
    switch (this) {
      case PartyTransactionType.openingBalance:
        return 'Opening Balance';
      case PartyTransactionType.invoice:
        return 'Invoice';
      case PartyTransactionType.invoiceSettlement:
        return 'Settlement at Invoice';
      case PartyTransactionType.paymentCollection:
        return 'Receipt Voucher';
      case PartyTransactionType.paymentSettlement:
        return 'Payment Voucher';
      case PartyTransactionType.chequeReversal:
        return 'Cheque Clearance Reversal';
      case PartyTransactionType.adjustment:
        return 'Account Adjustment';
      case PartyTransactionType.returnTransaction:
        return 'Return Invoice';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static PartyTransactionType fromString(String val) {
    switch (val) {
      case 'invoice':
        return PartyTransactionType.invoice;
      case 'invoice_settlement':
        return PartyTransactionType.invoiceSettlement;
      case 'payment_collection':
      case 'paymentCollection':
        return PartyTransactionType.paymentCollection;
      case 'payment_settlement':
      case 'paymentSettlement':
        return PartyTransactionType.paymentSettlement;
      case 'cheque_reversal':
        return PartyTransactionType.chequeReversal;
      case 'adjustment':
        return PartyTransactionType.adjustment;
      case 'return':
      case 'returnTransaction':
        return PartyTransactionType.returnTransaction;
      case 'opening_balance':
      case 'openingBalance':
      default:
        return PartyTransactionType.openingBalance;
    }
  }

  String toDbString() {
    switch (this) {
      case PartyTransactionType.openingBalance:
        return 'opening_balance';
      case PartyTransactionType.invoice:
        return 'invoice';
      case PartyTransactionType.invoiceSettlement:
        return 'invoice_settlement';
      case PartyTransactionType.paymentCollection:
        return 'payment_collection';
      case PartyTransactionType.paymentSettlement:
        return 'payment_settlement';
      case PartyTransactionType.chequeReversal:
        return 'cheque_reversal';
      case PartyTransactionType.adjustment:
        return 'adjustment';
      case PartyTransactionType.returnTransaction:
        return 'return';
    }
  }
}

/// Ledger accounting direction.
enum TransactionDirection {
  debit, // مدين (+)
  credit; // دائن (-)

  String get arabicName => this == TransactionDirection.debit ? 'مدين (+)' : 'دائن (-)';

  String get englishName => this == TransactionDirection.debit ? 'Debit (+)' : 'Credit (-)';

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static TransactionDirection fromString(String val) {
    return val == 'credit' ? TransactionDirection.credit : TransactionDirection.debit;
  }

  String toDbString() => this == TransactionDirection.credit ? 'credit' : 'debit';
}

/// An immutable double-entry movement in a customer or supplier statement of account.
class PartyTransaction extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final PartyType partyType;
  final String partyId;
  final PartyTransactionType transactionType;
  final Money amount;
  final TransactionDirection direction;
  final String? moneyAccountId;
  final String? moneyAccountName;
  final String? referenceId;
  final String? notes;
  final DateTime createdAt;

  PartyTransaction({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.partyType,
    required this.partyId,
    required this.transactionType,
    required this.amount,
    required this.direction,
    this.moneyAccountId,
    this.moneyAccountName,
    this.referenceId,
    this.notes,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        partyType,
        partyId,
        transactionType,
        amount,
        direction,
        moneyAccountId,
        moneyAccountName,
        referenceId,
        notes,
        createdAt,
      ];
}
