# Phase 7 Design Specification: Returns, Exchanges & Invoice Corrections Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview & Business Objectives
In real-world retail and distribution (especially Egyptian commercial environments), returns and exchanges are daily, high-friction operations. 
A merchant frequently encounters:
1. **Sales Returns (مرتجع مبيعات)**: A customer brings back an item (partially or fully). The item may be **resaleable** (returns to inventory shelf) or **damaged** (marked as damaged waste without increasing salable stock). The customer may receive **cash back**, **credit on account** (or debt reduction if they bought on credit), or **bank refund**.
2. **Supplier Purchase Returns (مرتجع مشتريات)**: Goods rejected or returned to supplier, reducing inventory and either recovering cash or deducting from supplier payables.
3. **Exchanges (استبدال الأصناف)**: A customer returns an item and takes another item in the same interaction, requiring calculation of the price difference (customer pays difference, merchant refunds difference, or even swap).
4. **Invoice Cancellation (إلغاء الفاتورة)**: Posted invoices are **never** hard deleted from the database. A void/cancel action marks the invoice as cancelled, requires a documented reason, automatically reverses inventory movements, restores balances/cash, and logs an audit trail.

---

## 2. Core Business Rules

- **BR-RET-01 (No Hard Delete)**: Once an invoice is posted (`sales` or `purchases`), it cannot be deleted from SQLite. Cancellation sets `status = 'cancelled'`, records `cancellationReason`, and executes reverse movements.
- **BR-RET-02 (Item Conditions)**:
  - `resaleable` (صالح لإعادة البيع): Inserts a `StockMovement` of type `'sale_return'`, increasing `stock_levels.current_stock`.
  - `damaged` (تالف / هالك): Records non-saleable return receipt and a corresponding `'damage'` write-off, keeping salable stock unchanged while maintaining audit trail and accounting for the physical good.
- **BR-RET-03 (Financial Settlement Precision)**:
  - Strict integer minor units (`Money`).
  - Cash refund reduces the target `money_accounts` balance and updates the active cash shift if cash drawer is selected.
  - Credit refund reduces customer debt (`parties.current_balance`) or reduces supplier debt for purchase returns. A cash refund received from the supplier is a separate account inflow and supplier settlement entry.
- **BR-RET-04 (Exchanges as Linked Atomic Transactions)**:
  - An exchange atomically creates a Return transaction + a new Sale transaction linked by `exchange_id`.
  - Computes net difference:
    - If Replacement Total > Return Total: customer pays delta (cash/credit).
    - If Replacement Total < Return Total: merchant refunds delta.
    - If Equal: zero-amount settlement with dual inventory updates.
- **BR-RET-05 (Egyptian Merchant UX & RTL)**:
  - Clear Arabic terminology: "مرتجع مبيعات", "استبدال", "مرتجع للمورد", "إلغاء الفاتورة", "حالة الصنف: سليم / تالف", "تسوية الفارق".

---

## 3. Database Schema (Drift SQLite)

### 3.1 `returns` table (`ReturnsTable`)
- `id`: Text (UUID Primary Key)
- `merchant_id`: Text
- `branch_id`: Text
- `return_number`: Text (e.g. `RET-0001`)
- `return_type`: Text (`sale_return`, `purchase_return`)
- `source_invoice_id`: Text nullable (Sale ID or Purchase ID)
- `source_invoice_number`: Text nullable
- `party_id`: Text nullable (Customer ID or Supplier ID)
- `party_name`: Text nullable
- `subtotal`: Int (minor units)
- `tax_amount`: Int (minor units)
- `total_amount`: Int (minor units)
- `refund_method`: Text (`cash`, `customer_balance`, `bank`, `exchange`)
- `money_account_id`: Text nullable
- `condition`: Text (`resaleable`, `damaged`, `mixed`)
- `notes`: Text nullable
- `exchange_invoice_id`: Text nullable
- `created_at`: DateTime

### 3.2 `return_items` table (`ReturnItemsTable`)
- `id`: Text (UUID Primary Key)
- `return_id`: Text (References `returns.id`)
- `source_invoice_item_id`: Text nullable only for approved unverified returns
- `quantity_scale`: Int (original unit scale snapshot)
- `tax_snapshot`: original rate/mode/base/tax and discount allocations
- `issued_cost_snapshot`: original issued carrying cost
- `product_id`: Text (References `products.id`)
- `product_name`: Text
- `unit_id`: Text nullable
- `unit_name`: Text nullable
- `base_unit_multiplier`: Int (Default 1)
- `quantity`: Int (raw value; paired with quantity_scale and original conversion snapshot)
- `unit_cost`: Int (minor units)
- `unit_price`: Int (minor units)
- `total_amount`: Int (minor units)
- `condition`: Text (`resaleable`, `damaged`)

### 3.3 Alterations to Existing Tables
- `sales` table:
  - Add `status`: Text default `'completed'` (`completed`, `cancelled`, `partially_returned`, `fully_returned`)
  - Add `cancellation_reason`: Text nullable
  - Add `cancelled_at`: DateTime nullable
- `purchases` table:
  - Add `status`: Text default `'completed'` (`completed`, `cancelled`, `partially_returned`, `fully_returned`)
  - Add `cancellation_reason`: Text nullable
  - Add `cancelled_at`: DateTime nullable

---

## 4. Domain & Repositories Architecture

### 4.1 Models
- `ReturnRecord` (`id`, `merchantId`, `branchId`, `returnNumber`, `returnType`, `sourceInvoiceId`, `sourceInvoiceNumber`, `partyId`, `partyName`, `totalAmount`, `refundMethod`, `condition`, `createdAt`, `items`)
- `ReturnItemRecord` (`id`, `returnId`, `productId`, `productName`, `quantity`, `unitCost`, `unitPrice`, `totalAmount`, `condition`)
- `ExchangeCart` (models returned items + new sale items, computes `netDifference = newItemsTotal - returnedItemsTotal`)

### 4.2 Repositories
- `ReturnRepository`:
  - `processSaleReturn({ ... })`: Atomic return, stock replenishment or scrap, refund cash/credit, audit.
  - `processPurchaseReturn({ ... })`: Atomic purchase return, stock deduction, money or payable credit, audit.
  - `processExchange({ ... })`: Atomic combination of return + sale with delta settlement.
  - `cancelSaleInvoice({ required String saleId, required String reason })`: Void sale, reverse stock, reverse payment/debt, audit.
  - `cancelPurchaseInvoice({ required String purchaseId, required String reason })`: Void purchase, reverse stock, reverse payment/debt, audit.
  - `getReturns({ required String merchantId, String? branchId, String? returnType })`: List returns with filtering.
  - `getReturnDetails(String returnId)`: Fetch return header with all item rows.

---

## 5. UI / Presentation & UX

1. **`ReturnFormScreen` (`/returns/new`)**:
   - Mode 1: From existing invoice (loads invoice items, allows choosing quantity to return up to original quantity minus prior net returns, checked atomically against source_invoice_item_id).
   - Mode 2: Direct return without receipt (search customer, pick product).
   - Condition toggle per item: "سليم / قابل للبيع" vs "تالف / هالك".
   - Refund destination selector: "كاش من الخزينة", "تخفيض حساب العميل", "حساب بنكي".
2. **`ExchangeScreen` (`/exchanges/new`)**:
   - Step 1: Select items to return.
   - Step 2: Select replacement items to buy.
   - Live Summary Card:
     - إجمالي المرتجع: 150 ج.م
     - إجمالي الأصناف الجديدة: 200 ج.م
     - صافي الفارق المطلوب من العميل: +50 ج.م (أو مستحق للعميل إذا كان سالباً).
   - Single-tap confirmation.
3. **`ReturnsListScreen` (`/returns`)**:
   - List of all return transactions with filters: "الكل", "مرتجعات مبيعات", "مرتجعات مشتريات".
   - Details dialog/view showing items and condition badges.
4. **Detail Screen Enhancements**:
   - `SaleDetailScreen`: Add "عمل مرتجع / استبدال" and "إلغاء الفاتورة" buttons (with status badge showing "ملغاة" or "تم الإرجاع").
   - `PurchaseDetailScreen`: Add "مرتجع للمورد" and "إلغاء الفاتورة".

---

## V4.3 Required Revision and Settlement Implementation

Implement InvoiceRevision aggregate and preview/post use-cases per contract §5: immutable before/after line snapshots, prior revision, delta stock/value/party/tax/allocations, approval binding and atomic outbox. Do not count cancellation as invoice correction. Model split ReturnSettlement allocations and source-line cumulative return limits. Use separate posting_state, return_state, payment_state and receipt_state columns per contract, replacing overloaded status examples above.

Cancellation is allowed only without later settlements/returns/exchanges/revisions; otherwise route to corrective documents. Add regression scenarios for repeated return, cancellation after return, paid purchase return and exchange net settlement.
