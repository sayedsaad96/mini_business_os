import '../../../../core/money/money.dart';
import '../models/invoice_revision.dart';
import '../models/invoice_price_correction.dart';
import '../models/sale_price_correction.dart';

abstract interface class InvoiceRevisionRepository {
  Future<List<InvoiceRevision>> history(InvoiceRevisionTarget target);
  Future<InvoiceRevision> correctNotes(InvoiceNoteCorrection correction);
  Future<SalePriceCorrectionQuote> previewSalePriceCorrection({
    required InvoiceRevisionTarget target,
    required String itemId,
    required Money unitPrice,
    bool creditCustomerBalance = false,
    String? refundAccountId,
  });
  Future<InvoiceRevision> correctSalePrice(
    SalePriceCorrection correction, {
    String? approvalId,
  });
  Future<InvoicePriceCorrectionQuote> previewPurchasePriceCorrection({
    required InvoiceRevisionTarget target,
    required String itemId,
    required Money unitPrice,
    bool creditSupplierBalance = false,
    String? refundAccountId,
  });
  Future<InvoiceRevision> correctPurchasePrice(
    InvoicePriceCorrection correction, {
    String? approvalId,
  });
}
