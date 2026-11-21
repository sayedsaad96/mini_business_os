import '../../../../core/money/money.dart';
import 'invoice_revision.dart';

class InvoicePriceCorrection {
  const InvoicePriceCorrection({
    required this.id,
    required this.target,
    required this.itemId,
    required this.unitPrice,
    required this.previousRevisionId,
    required this.previewId,
    required this.reason,
    this.creditCustomerBalance = false,
  });

  final String id, itemId, previewId, reason;
  final InvoiceRevisionTarget target;
  final Money unitPrice;
  final String? previousRevisionId;
  final bool creditCustomerBalance;
}

class InvoicePriceCorrectionQuote {
  const InvoicePriceCorrectionQuote({
    required this.previousRevisionId,
    required this.previewId,
    required this.originalUnitPrice,
    required this.newUnitPrice,
    required this.netCredit,
    required this.taxCredit,
    required this.creditAmount,
    required this.remainingAfter,
    required this.customerBalanceCredit,
  });

  final String? previousRevisionId;
  final String previewId;
  final Money originalUnitPrice,
      newUnitPrice,
      netCredit,
      taxCredit,
      creditAmount,
      remainingAfter,
      customerBalanceCredit;
}
