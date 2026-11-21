import '../../../../core/money/money.dart';
import '../../../sales/domain/models/sale_invoice.dart';
import '../../../sales/domain/models/sale_item.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../models/return_enums.dart';
import '../models/return_item_record.dart';
import '../models/return_record.dart';
import '../models/source_return_pricing.dart';

abstract class ReturnRepository {
  /// Loads the remaining refundable amounts of verified invoice lines.
  Future<Map<String, SourceReturnPricing>> loadSourcePricing({
    required String merchantId,
    required String branchId,
    required String invoiceId,
    required ReturnType type,
  });

  /// Processes a customer sales return ("مرتجع مبيعات").
  /// Atomically inserts return records, updates stock levels (resaleable vs damaged),
  /// refunds cash or customer debt balance, updates source sale status, and logs audit.
  Future<String> processSaleReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourceSaleId,
    String? approvalId,
  });

  /// Processes a purchase return to supplier ("مرتجع مشتريات").
  /// Atomically inserts return records, deducts returned stock,
  /// deducts supplier payable or adds refund to money account, and logs audit.
  Future<String> processPurchaseReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourcePurchaseId,
    String? approvalId,
  });

  /// Processes an item exchange ("استبدال").
  /// Atomically creates return transaction + new sales invoice linked by exchangeId,
  /// updates stock movements for both sides, and settles the net monetary difference.
  Future<String> processExchange({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> returnItems,
    required SaleInvoice newSale,
    required List<SaleItem> newItems,
    required List<SalePayment> payments,
    String? approvalId,
    String? replacementApprovalId,
    Money? expectedNetDifference,
  });

  /// Cancels / Voids a posted sale invoice without hard delete ("إلغاء الفاتورة").
  /// Updates status to 'cancelled', records cancellation reason,
  /// reverses stock movements back to inventory, reverses cash or customer credit,
  /// and writes an audit log.
  Future<void> cancelSaleInvoice({
    required String saleId,
    required String merchantId,
    required String branchId,
    required String reason,
    String? approvalId,
  });

  /// Cancels / Voids a posted purchase invoice without hard delete.
  /// Updates status to 'cancelled', records reason, reverses stock movements,
  /// reverses cash or supplier payables, and writes an audit log.
  Future<void> cancelPurchaseInvoice({
    required String purchaseId,
    required String merchantId,
    required String branchId,
    required String reason,
    String? approvalId,
  });

  /// Retrieves list of return transactions with optional filters.
  Future<List<ReturnRecord>> getReturns({
    required String merchantId,
    String? branchId,
    ReturnType? returnType,
    DateTime? fromDate,
    DateTime? toDate,
  });

  /// Fetches a single return record including its item rows.
  Future<ReturnRecord?> getReturnDetails(String returnId);

  /// Generates the next sequential return number (e.g. "RET-0001").
  Future<String> generateNextReturnNumber(String merchantId, String branchId);
}
