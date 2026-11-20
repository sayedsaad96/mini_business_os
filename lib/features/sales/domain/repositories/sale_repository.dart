import '../models/sale_invoice.dart';
import '../models/sale_item.dart';
import '../models/sale_payment.dart';

abstract class SaleRepository {
  /// Executes atomic checkout: persists sale header, items, payments,
  /// decrements inventory in base units, appends immutable stock movements,
  /// updates target money accounts, and records customer debt & party transaction if any remaining amount.
  Future<String> checkoutSale({
    required SaleInvoice sale,
    required List<SaleItem> items,
    required List<SalePayment> payments,
    String? approvalId,
  });

  /// Retrieves list of sales invoices with optional filters
  Future<List<SaleInvoice>> getSales({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? customerId,
    String? searchQuery,
  });

  /// Retrieves single sale by ID
  Future<SaleInvoice?> getSaleById(String saleId);

  /// Retrieves line items for a sale
  Future<List<SaleItem>> getSaleItems(String saleId);

  /// Retrieves payment allocations for a sale
  Future<List<SalePayment>> getSalePayments(String saleId);

  /// Generates next sequential invoice number for a branch (e.g. "INV-0001")
  Future<String> generateNextInvoiceNumber(String merchantId, String branchId);
}
