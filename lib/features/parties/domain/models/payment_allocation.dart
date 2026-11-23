import '../../../../core/money/money.dart';

class PaymentAllocationRequest {
  final String invoiceId;
  final String? installmentId;
  final Money amount;

  const PaymentAllocationRequest({
    required this.invoiceId,
    this.installmentId,
    required this.amount,
  });
}

class PaymentTarget {
  final String invoiceId;
  final String invoiceNumber;
  final String? installmentId;
  final DateTime dueDate;
  final Money outstanding;
  final bool needsReview;
  final bool isReopenedBalance;

  const PaymentTarget({
    required this.invoiceId,
    required this.invoiceNumber,
    this.installmentId,
    required this.dueDate,
    required this.outstanding,
    this.needsReview = false,
    this.isReopenedBalance = false,
  });
}

class PaymentInstallmentDraft {
  final Money amount;
  final DateTime dueDate;
  final bool calendarDate;

  const PaymentInstallmentDraft({
    required this.amount,
    required this.dueDate,
    this.calendarDate = false,
  });
}

class InvoiceInstallmentAdjustment {
  const InvoiceInstallmentAdjustment({
    required this.installmentId,
    required this.dueDate,
    required this.previousOutstanding,
    required this.remainingAfter,
  });

  final String installmentId;
  final DateTime dueDate;
  final Money previousOutstanding;
  final Money remainingAfter;
}

class PaymentAllocationSummary {
  final Money amount;
  final Money allocated;
  final bool reversed;
  final int refundedMinorUnits;

  const PaymentAllocationSummary({
    required this.amount,
    required this.allocated,
    this.reversed = false,
    this.refundedMinorUnits = 0,
  });

  Money get refunded => Money(refundedMinorUnits, currency: amount.currency);
  Money get unallocated => reversed
      ? Money.zero(currency: amount.currency)
      : amount - allocated - refunded;
}
