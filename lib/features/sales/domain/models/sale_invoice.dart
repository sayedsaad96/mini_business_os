import '../../../../core/money/money.dart';

enum PaymentStatus {
  paid('مدفوع بالكامل', 'Fully Paid'),
  partiallyPaid('مدفوع جزئياً (متبقي آجل)', 'Partially Paid (Balance Due)'),
  unpaid('آجل بالكامل (غير مدفوع)', 'Unpaid (Credit)');

  final String arabicName;
  final String englishName;
  const PaymentStatus(this.arabicName, this.englishName);

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static PaymentStatus fromString(String value) {
    switch (value) {
      case 'paid':
        return PaymentStatus.paid;
      case 'partially_paid':
        return PaymentStatus.partiallyPaid;
      case 'unpaid':
      default:
        return PaymentStatus.unpaid;
    }
  }

  String toDbString() {
    switch (this) {
      case PaymentStatus.paid:
        return 'paid';
      case PaymentStatus.partiallyPaid:
        return 'partially_paid';
      case PaymentStatus.unpaid:
        return 'unpaid';
    }
  }
}

enum SaleStatus {
  completed('مكتملة', 'Completed'),
  cancelled('ملغاة', 'Cancelled'),
  refunded('مسترجعة', 'Refunded');

  final String arabicName;
  final String englishName;
  const SaleStatus(this.arabicName, this.englishName);

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static SaleStatus fromString(String value) {
    switch (value) {
      case 'cancelled':
        return SaleStatus.cancelled;
      case 'refunded':
        return SaleStatus.refunded;
      case 'completed':
      default:
        return SaleStatus.completed;
    }
  }

  String toDbString() {
    switch (this) {
      case SaleStatus.completed:
        return 'completed';
      case SaleStatus.cancelled:
        return 'cancelled';
      case SaleStatus.refunded:
        return 'refunded';
    }
  }
}

class SaleInvoice {
  final String id;
  final String merchantId;
  final String branchId;
  final String? deviceId;
  final String? cashierId;
  final String invoiceNumber;
  final String customerId;
  final String? customerName;
  final bool customerIsWalkIn;
  final Money subtotal;
  final Money discountAmount;
  final Money taxAmount;
  final Money totalAmount;
  final Money paidAmount;
  final Money remainingAmount;
  final Money customerBalanceCredit;
  final Money priceRefundAmount;
  final PaymentStatus paymentStatus;
  final SaleStatus status;
  final String? cancellationReason;
  final DateTime? cancelledAt;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SaleInvoice({
    required this.id,
    required this.merchantId,
    required this.branchId,
    this.deviceId,
    this.cashierId,
    required this.invoiceNumber,
    required this.customerId,
    this.customerName,
    this.customerIsWalkIn = false,
    required this.subtotal,
    required this.discountAmount,
    required this.taxAmount,
    required this.totalAmount,
    required this.paidAmount,
    required this.remainingAmount,
    this.customerBalanceCredit = const Money(0),
    this.priceRefundAmount = const Money(0),
    required this.paymentStatus,
    this.status = SaleStatus.completed,
    this.cancellationReason,
    this.cancelledAt,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isFullyPaid => remainingAmount.isZero;
  bool get isCreditSale => remainingAmount.isPositive;

  SaleInvoice copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? deviceId,
    String? cashierId,
    String? invoiceNumber,
    String? customerId,
    String? customerName,
    bool? customerIsWalkIn,
    Money? subtotal,
    Money? discountAmount,
    Money? taxAmount,
    Money? totalAmount,
    Money? paidAmount,
    Money? remainingAmount,
    Money? customerBalanceCredit,
    Money? priceRefundAmount,
    PaymentStatus? paymentStatus,
    SaleStatus? status,
    String? cancellationReason,
    DateTime? cancelledAt,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SaleInvoice(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      cashierId: cashierId ?? this.cashierId,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerIsWalkIn: customerIsWalkIn ?? this.customerIsWalkIn,
      subtotal: subtotal ?? this.subtotal,
      discountAmount: discountAmount ?? this.discountAmount,
      taxAmount: taxAmount ?? this.taxAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      remainingAmount: remainingAmount ?? this.remainingAmount,
      customerBalanceCredit: customerBalanceCredit ?? this.customerBalanceCredit,
      priceRefundAmount: priceRefundAmount ?? this.priceRefundAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      status: status ?? this.status,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
