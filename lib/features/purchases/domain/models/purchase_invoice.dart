import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

enum PurchasePaymentStatus {
  paid,
  partiallyPaid,
  unpaid,
  settledByReturn;

  String get arabicName {
    switch (this) {
      case PurchasePaymentStatus.paid:
        return 'مدفوع بالكامل';
      case PurchasePaymentStatus.partiallyPaid:
        return 'مدفوع جزئياً';
      case PurchasePaymentStatus.unpaid:
        return 'آجل بالكامل';
      case PurchasePaymentStatus.settledByReturn:
        return 'مسوى بالمرتجع';
    }
  }

  String get englishName {
    switch (this) {
      case PurchasePaymentStatus.paid:
        return 'Fully Paid';
      case PurchasePaymentStatus.partiallyPaid:
        return 'Partially Paid';
      case PurchasePaymentStatus.unpaid:
        return 'Unpaid (Credit)';
      case PurchasePaymentStatus.settledByReturn:
        return 'Settled by Return';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

enum PurchasePaymentTerms {
  immediate,
  net7,
  net15,
  net30,
  net60,
  weekly,
  monthly,
  custom,
  openCredit;

  String get arabicName {
    switch (this) {
      case PurchasePaymentTerms.immediate:
        return 'سداد فوري (كاش)';
      case PurchasePaymentTerms.net7:
        return 'آجل 7 أيام';
      case PurchasePaymentTerms.net15:
        return 'آجل 15 يوماً';
      case PurchasePaymentTerms.net30:
        return 'آجل 30 يوماً';
      case PurchasePaymentTerms.net60:
        return 'آجل 60 يوماً';
      case PurchasePaymentTerms.weekly:
        return 'أقساط أسبوعية';
      case PurchasePaymentTerms.monthly:
        return 'أقساط شهرية';
      case PurchasePaymentTerms.custom:
        return 'أقساط مخصصة';
      case PurchasePaymentTerms.openCredit:
        return 'حساب مفتوح (آجل)';
    }
  }

  String get englishName {
    switch (this) {
      case PurchasePaymentTerms.immediate:
        return 'Immediate (Cash)';
      case PurchasePaymentTerms.net7:
        return 'Net 7 Days';
      case PurchasePaymentTerms.net15:
        return 'Net 15 Days';
      case PurchasePaymentTerms.net30:
        return 'Net 30 Days';
      case PurchasePaymentTerms.net60:
        return 'Net 60 Days';
      case PurchasePaymentTerms.weekly:
        return 'Weekly Installments';
      case PurchasePaymentTerms.monthly:
        return 'Monthly Installments';
      case PurchasePaymentTerms.custom:
        return 'Custom Installments';
      case PurchasePaymentTerms.openCredit:
        return 'Open Credit';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  DateTime? defaultDueDateFrom(DateTime issueDate) {
    switch (this) {
      case PurchasePaymentTerms.immediate:
        return issueDate;
      case PurchasePaymentTerms.net7:
      case PurchasePaymentTerms.weekly:
        return issueDate.add(const Duration(days: 7));
      case PurchasePaymentTerms.net15:
        return issueDate.add(const Duration(days: 15));
      case PurchasePaymentTerms.net30:
      case PurchasePaymentTerms.monthly:
        return issueDate.add(const Duration(days: 30));
      case PurchasePaymentTerms.net60:
        return issueDate.add(const Duration(days: 60));
      case PurchasePaymentTerms.custom:
      case PurchasePaymentTerms.openCredit:
        return null;
    }
  }
}

enum PurchaseStatus {
  received,
  ordered,
  cancelled;

  String get arabicName {
    switch (this) {
      case PurchaseStatus.received:
        return 'تم الاستلام والتوريد';
      case PurchaseStatus.ordered:
        return 'أمر شراء معلق';
      case PurchaseStatus.cancelled:
        return 'ملغي';
    }
  }

  String get englishName {
    switch (this) {
      case PurchaseStatus.received:
        return 'Received & Stocked';
      case PurchaseStatus.ordered:
        return 'Pending Purchase Order';
      case PurchaseStatus.cancelled:
        return 'Cancelled';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

class PurchaseInvoice extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final String invoiceNumber;
  final String? supplierInvoiceNumber;
  final String supplierId;
  final String? supplierName;
  final Money subtotal;
  final Money discountAmount;
  final Money taxAmount;
  final Money totalAmount;
  final Money paidAmount;
  final Money remainingAmount;
  final Money returnedCreditAmount;
  final Money supplierBalanceCredit;
  final Money priceRefundAmount;
  final PurchasePaymentStatus paymentStatus;
  final PurchasePaymentTerms paymentTerms;
  final DateTime? dueDate;
  final PurchaseStatus status;
  final String? cancellationReason;
  final DateTime? cancelledAt;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PurchaseInvoice({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.invoiceNumber,
    this.supplierInvoiceNumber,
    required this.supplierId,
    this.supplierName,
    required this.subtotal,
    this.discountAmount = const Money(0),
    this.taxAmount = const Money(0),
    required this.totalAmount,
    this.paidAmount = const Money(0),
    this.remainingAmount = const Money(0),
    this.returnedCreditAmount = const Money(0),
    this.supplierBalanceCredit = const Money(0),
    this.priceRefundAmount = const Money(0),
    this.paymentStatus = PurchasePaymentStatus.paid,
    this.paymentTerms = PurchasePaymentTerms.immediate,
    this.dueDate,
    this.status = PurchaseStatus.received,
    this.cancellationReason,
    this.cancelledAt,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isFullyPaid => remainingAmount.isZero;
  bool get isCreditPurchase => remainingAmount > Money.zero();

  static final RegExp _technicalRefPattern = RegExp(
    r'^P-[0-9a-fA-F]+-[0-9a-fA-F]+-(\d+)-(\d+)$',
  );

  /// Short human-readable business reference for display and lookup.
  /// Leaves non-posting references untouched.
  String get displayReference {
    final match = _technicalRefPattern.firstMatch(invoiceNumber);
    if (match == null) return invoiceNumber;
    final epoch = int.parse(match.group(1)!);
    final seq = match.group(2)!.padLeft(4, '0');
    return epoch == 1 ? 'PUR-$seq' : 'PUR-E$epoch-$seq';
  }

  bool get hasTechnicalReference => displayReference != invoiceNumber;

  PurchaseInvoice copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? invoiceNumber,
    String? supplierInvoiceNumber,
    String? supplierId,
    String? supplierName,
    Money? subtotal,
    Money? discountAmount,
    Money? taxAmount,
    Money? totalAmount,
    Money? paidAmount,
    Money? remainingAmount,
    Money? returnedCreditAmount,
    Money? supplierBalanceCredit,
    Money? priceRefundAmount,
    PurchasePaymentStatus? paymentStatus,
    PurchasePaymentTerms? paymentTerms,
    DateTime? dueDate,
    PurchaseStatus? status,
    String? cancellationReason,
    DateTime? cancelledAt,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PurchaseInvoice(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      supplierInvoiceNumber: supplierInvoiceNumber ?? this.supplierInvoiceNumber,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      subtotal: subtotal ?? this.subtotal,
      discountAmount: discountAmount ?? this.discountAmount,
      taxAmount: taxAmount ?? this.taxAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      remainingAmount: remainingAmount ?? this.remainingAmount,
      returnedCreditAmount: returnedCreditAmount ?? this.returnedCreditAmount,
      supplierBalanceCredit: supplierBalanceCredit ?? this.supplierBalanceCredit,
      priceRefundAmount: priceRefundAmount ?? this.priceRefundAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentTerms: paymentTerms ?? this.paymentTerms,
      dueDate: dueDate ?? this.dueDate,
      status: status ?? this.status,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        invoiceNumber,
        supplierInvoiceNumber,
        supplierId,
        supplierName,
        subtotal,
        discountAmount,
        taxAmount,
        totalAmount,
        paidAmount,
        remainingAmount,
        returnedCreditAmount,
        supplierBalanceCredit,
        priceRefundAmount,
        paymentStatus,
        paymentTerms,
        dueDate,
        status,
        cancellationReason,
        cancelledAt,
        notes,
        createdAt,
        updatedAt,
      ];
}
