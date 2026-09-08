import '../models/purchase_invoice.dart';
import '../models/purchase_item.dart';
import '../models/purchase_payment.dart';

abstract class PurchaseRepository {
  /// Atomically receives a purchase invoice:
  /// - Persists purchase header, lines, and payment records
  /// - Increases inventory stock levels in base units
  /// - Recalculates Moving Weighted Average (MWA) unit cost and updates product purchase cost
  /// - Logs positive immutable stock movements of type 'purchase'
  /// - Deducts paid amounts from target money accounts (cash outflow)
  /// - Increases supplier payable balance (credit) and logs party transaction if remaining amount > 0
  /// - Creates a tamper-evident audit log
  Future<String> receivePurchase({
    required PurchaseInvoice purchase,
    required List<PurchaseItem> items,
    required List<PurchasePayment> payments,
  });

  /// Retrieves list of purchase invoices with optional filters
  Future<List<PurchaseInvoice>> getPurchases({
    String? merchantId,
    String? branchId,
    String? supplierId,
    DateTime? fromDate,
    DateTime? toDate,
    String? searchQuery,
  });

  /// Retrieves single purchase by ID
  Future<PurchaseInvoice?> getPurchaseById(String purchaseId);

  /// Retrieves line items for a purchase
  Future<List<PurchaseItem>> getPurchaseItems(String purchaseId);

  /// Retrieves payment allocations for a purchase
  Future<List<PurchasePayment>> getPurchasePayments(String purchaseId);

  /// Generates next sequential purchase invoice number for a branch (e.g. "PUR-0001")
  Future<String> generateNextInvoiceNumber(String merchantId, String branchId);
}
