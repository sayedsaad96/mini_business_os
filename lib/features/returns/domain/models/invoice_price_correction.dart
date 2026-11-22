import '../../../../core/money/money.dart';
import '../../../parties/domain/models/payment_allocation.dart';
import 'invoice_revision.dart';

export '../../../parties/domain/models/payment_allocation.dart'
    show InvoiceInstallmentAdjustment;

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
    this.creditSupplierBalance = false,
    this.refundAccountId,
  });

  final String id, itemId, previewId, reason;
  final InvoiceRevisionTarget target;
  final Money unitPrice;
  final String? previousRevisionId;
  final bool creditCustomerBalance;
  final bool creditSupplierBalance;
  final String? refundAccountId;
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
    required this.supplierBalanceCredit,
    required this.refundAmount,
    this.refundAccountName,
    this.installmentAdjustments = const [],
    this.inventoryPriceCredit,
    this.soldCostPriceCredit,
  });

  final String? previousRevisionId;
  final String previewId;
  final Money originalUnitPrice,
      newUnitPrice,
      netCredit,
      taxCredit,
      creditAmount,
      remainingAfter,
      customerBalanceCredit,
      supplierBalanceCredit,
      refundAmount;
  final String? refundAccountName;
  final Money? inventoryPriceCredit;
  final Money? soldCostPriceCredit;
  final List<InvoiceInstallmentAdjustment> installmentAdjustments;
}
