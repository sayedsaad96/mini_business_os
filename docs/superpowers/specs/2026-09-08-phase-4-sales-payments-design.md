# Phase 4 Design Specification: Sales & Payments Engine (Invoicing, Multi-Payment, Drawer Integration & Offline POS)

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview & Business Intent

In accordance with:
- `docs/00_README.md`, `docs/02_MVP_PRODUCT_SPEC.md`
- `docs/03_UX_UI_BRIEF.md` (Sections 7 & 8: Sale UX & Payment UX)
- `docs/04_PRD.md` (FR-006 Sales, BR-001 No hard deletes, BR-003 Stock movements, BR-004 Target money accounts, BR-005 Split payments, BR-008 Price snapshot)
- `docs/08_INVENTORY_PRICING_ENGINE.md` (Dynamic Pricing, Price Snapshots, Quantity Precision)
- `docs/09_PAYMENTS_RECEIVABLES_PAYABLES.md` (Split Payments, Receivables)
- `docs/11_FLUTTER_IMPLEMENTATION_SOP.md` (Section 10: Local Transaction Example & Phase 4: Sales + Payments)

Phase 4 implements the **Sales & Payments Engine**:
1. **Sales & Items Drift Tables (`sales_table.dart`, `sale_items_table.dart`, `payments_table.dart`):** Local relational representation with price snapshots, unit factors, and payment tracking.
2. **Deterministic Cart Engine (`Cart`, `CartItem`):** Live in-memory shopping cart supporting barcode scan, product search, multi-unit selection (e.g. piece vs box), price override, and discounts.
3. **Atomic Multi-Entity Checkout Transaction (`SaleRepositoryImpl.checkoutSale`):** Executes in a single SQLite atomic transaction:
   - Persists Sale header & Sale items.
   - Records payments targeting specific `MoneyAccount`s (Cash Drawer, InstaPay, Mobile Wallet, Bank).
   - Increments target `MoneyAccount` balances.
   - Posts full invoice debit and separate receipt credits with PaymentAllocations; derives remaining debt without double counting.
   - Deducts inventory from `StockLevelsTable` and appends immutable `StockMovementsTable` entries.
   - Emits append-only `AuditLogs` entry.
4. **Fast POS / Cashier Interface (`PosScreen`):** Responsive desktop 2-pane / mobile step layout with autofocus barcode/name search, quick customer selection, cart modification, and 1-tap checkout.
5. **Checkout & Multi-Payment Dialog (`SaleCheckoutDialog`):** Quick full cash, full credit, or split multi-payment rows (Cash + Wallet + InstaPay + Remaining Debt) with cash change calculation.
6. **Receipt & Invoice Viewer (`SaleDetailScreen`, `SalesListScreen`):** Itemized breakdown, payment allocations, printable thermal receipt layout, and sales history.

---

## 2. Core Business Rules & Integrity Guarantees

1. **BR-001 (No Posted Invoice Hard Delete):** Sales invoices once completed are immutable. Cancellations/returns must create reversing transactions (Phase 7).
2. **BR-003 (Inventory Ledger Consistency):** Every sale line item automatically reduces branch stock in base inventory units (`quantity * baseUnitMultiplier`) and creates an immutable `StockMovement` of type `sale`.
3. **BR-004 & BR-005 (Target Money Accounts & Split Payments):**
   - Every cash or digital payment targets an active `MoneyAccount`.
   - Invoices can be split across multiple payment methods (e.g. 500 Cash + 200 InstaPay + 300 Credit).
4. **BR-006 (Customer Balance Derivation):** Full invoice amount posts as customer debit; each payment posts a separate credit and allocation atomically. Remaining debt is the resulting projection, not an additional ledger entry.
5. **BR-008 & BR-015 (Price & Cost Snapshots):**
   - Each line item captures `unitPrice` and Moving Weighted Average `costPriceSnapshot` at time of sale.
   - Subsequent price updates to the product catalog NEVER alter historical invoices.
6. **V4 Precision Rule (Zero Floating Point):**
   - All prices, discounts, taxes, paid amounts, and balances stored strictly as integer minor units (`Money`).
   - Quantities stored as fixed-scale integers (`Quantity`).

---

## 3. Database Schema (Drift 2.x)

### 3.1 SalesTable (`sales_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn` (multi-tenant isolation)
- `branchId`: `TextColumn` (branch isolation)
- `deviceId`: `TextColumn` nullable (originating device)
- `cashierId`: `TextColumn` nullable (staff identifier)
- `invoiceNumber`: `TextColumn` (human-readable sequential number e.g. "INV-0001")
- `customerId`: `TextColumn` (references `CustomersTable`, defaults to 'cust-general-cash')
- `subtotal`: `IntColumn` (sum of line items before invoice discount, minor units)
- `discountAmount`: `IntColumn` (invoice-level discount, minor units)
- `taxAmount`: `IntColumn` (tax amount, minor units, default 0)
- `totalAmount`: `IntColumn` (final total: `subtotal - discountAmount + taxAmount`, minor units)
- `paidAmount`: `IntColumn` (sum of payments received, minor units)
- `remainingAmount`: `IntColumn` (outstanding debt: `totalAmount - paidAmount`, minor units)
- `paymentStatus`: `TextColumn` ('paid', 'partially_paid', 'unpaid')
- `status`: `TextColumn` ('completed', 'cancelled', 'refunded', default 'completed')
- `notes`: `TextColumn` nullable
- `createdAt`: `DateTimeColumn`
- `updatedAt`: `DateTimeColumn`

### 3.2 SaleItemsTable (`sale_items_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `saleId`: `TextColumn` (foreign key to `SalesTable`)
- `productId`: `TextColumn` (foreign key to `ProductsTable`)
- `productName`: `TextColumn` (snapshot)
- `productBarcode`: `TextColumn` nullable (snapshot)
- `unitId`: `TextColumn` (foreign key to `UnitsTable`)
- `unitName`: `TextColumn` (snapshot e.g. "متر", "قطعة", "دستة")
- `quantityValue`: `IntColumn` (integer raw quantity value)
- `quantityScale`: `IntColumn` (scale e.g. 1 or 1000)
- `baseUnitMultiplier`: `IntColumn` (packaging factor e.g. 12 pieces per dozen, default 1)
- `unitPrice`: `IntColumn` (selling price per unit at sale time, minor units)
- `costPriceSnapshot`: `IntColumn` (MWA cost at sale time, minor units)
- `discountAmount`: `IntColumn` (line-level discount, minor units)
- `totalPrice`: `IntColumn` (line total after discount, minor units)
- `createdAt`: `DateTimeColumn`

### 3.3 PaymentsTable (`payments_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn`
- `branchId`: `TextColumn`
- `saleId`: `TextColumn` (foreign key to `SalesTable`)
- `moneyAccountId`: `TextColumn` (foreign key to `MoneyAccountsTable`)
- `amount`: `IntColumn` (minor units paid)
- `paymentMethod`: `TextColumn` ('cash', 'card', 'wallet', 'instapay', 'bank_transfer', 'other')
- `referenceNumber`: `TextColumn` nullable (receipt / transfer ref)
- `notes`: `TextColumn` nullable
- `createdAt`: `DateTimeColumn`

---

## 4. Domain Layer

### 4.1 Entities & Models
- `SaleInvoice`: Aggregate root representing a completed or loaded sale.
- `SaleItem`: Immutable line item with calculated gross and net values.
- `SalePayment`: Payment entry targeting a financial account.
- `CartItem`: In-memory mutable cart line with unit selection (base vs packaging), quantity modifier, custom price override, and discount.
- `Cart`: In-memory shopping cart computing `subtotal`, `discountAmount`, `netTotal`, item count, and validation checks.

### 4.2 Repositories
- `SaleRepository`:
  - `Future<String> checkoutSale(SaleInvoice sale, List<SaleItem> items, List<SalePayment> payments)`
  - `Future<List<SaleInvoice>> getSales({String? merchantId, String? branchId, DateTime? fromDate, DateTime? toDate, String? customerId, String? query})`
  - `Future<SaleInvoice?> getSaleById(String saleId)`
  - `Future<List<SaleItem>> getSaleItems(String saleId)`
  - `Future<List<SalePayment>> getSalePayments(String saleId)`
  - `Future<String> generateNextInvoiceNumber(String merchantId, String branchId)`

---

## 5. Presentation Layer & UI Specifications

### 5.1 POS Screen (`PosScreen`)
- **Desktop/Tablet Two-Pane Layout:**
  - **Left Pane (40% width):** The Live Ticket / Cart.
    - Customer selection header (chips for "عميل نقدي عام" or search existing customer / quick add).
    - Scrollable Cart Item list with quantity stepper (`+` / `-`), unit selector badge, editable price modal/dialog, discount, line total, and delete button.
    - Financial summary footer: Subtotal, Discount, Net Payable.
    - Large Primary Emerald Checkout button ("إتمام ودفع الفاتورة").
  - **Right Pane (60% width):** Product Catalog & Fast Entry.
    - Barcode input / Live text search (auto-focused for physical USB barcode scanners).
    - Category filter chips (horizontal scroll).
    - Grid of product cards displaying name, current stock badge, base unit, and selling price in EGP. Single tap adds 1 unit to cart.
- **Mobile Responsive Flow:**
  - Full-screen product picker with sticky bottom cart bar showing total items, amount, and "عرض السلة / الدفع" button opening a bottom sheet or checkout step.

### 5.2 Checkout Dialog (`SaleCheckoutDialog`)
- **Fast 1-Tap Payment Shortcuts:**
  - **[دفع نقدي فوري بالكامل (كاش)]**: Populates 100% of the total to the primary Cash Drawer and enables entering "المبلغ المستلم" to show "الباقي للعميل (Change)" instantly.
  - **[آجل بالكامل على الحساب (شكك)]**: Disabled if customer is general cash ("عميل نقدي عام"), assigns 100% to remaining due.
  - **[دفع مجزأ / متعدد (Split Payment)]**: Enables adding multiple payment lines (e.g. 500 EGP Cash Drawer + 300 EGP InstaPay + 200 EGP Due).
- Visual feedback on payment completion: warns if overpaid or validates underpaid as remaining debt.

### 5.3 Invoice Details & Receipt Screen (`SaleDetailScreen`)
- Clean thermal receipt preview:
  - Header: Merchant name, branch, date/time, cashier name, sequential invoice number.
  - Customer info & balance before/after invoice.
  - Itemized table: Product, Unit, Qty, Unit Price, Line Total.
  - Financial totals: Subtotal, Discounts, Net Total, Paid Breakdown by Account, Remaining Due.
  - Print / Share action buttons.

### 5.4 Sales Invoices History (`SalesListScreen`)
- List of past sales invoices with search by invoice number or customer name, date range filters, and total sales KPI metrics.

---

## 6. Verification & Testing Plan

1. **Database Tables Tests (`sales_tables_test.dart`):**
   - Insert and query Sales, SaleItems, and Payments.
2. **Domain Tests (`sales_domain_test.dart`):**
   - Cart calculations (addition, quantity changes, unit conversion multipliers, line discounts, invoice discounts).
   - Zero-floating-point financial integrity checks.
3. **Repository Integration Tests (`sale_repository_test.dart`):**
   - Atomic checkout: Stock deducted from `StockLevelsTable`, `StockMovementsTable` created.
   - Cash checkout: Target `MoneyAccount` balance incremented.
   - Credit checkout: Customer `currentBalance` increased, `PartyTransaction` recorded.
   - Split payment checkout: Multi-account updates + remaining debt allocation.
   - Invoice sequential numbering.
4. **State Management Tests (`pos_cubit_test.dart` & `sales_cubit_test.dart`):**
   - Cart state mutations, product selection, checkout completion.
5. **Widget Tests (`pos_screen_test.dart`):**
   - Fast POS rendering, search/barcode entry, adding items to cart, checkout dialog flow, receipt rendering.
6. **Full Suite & Static Analysis:**
   - 100% passing rate on `flutter test`.
   - 0 issues on `flutter analyze`.

---

## V4.3 Schema Completion Before Implementation

Replace invoice-specific payment storage with common Payment/PaymentAllocation contracts (legacy sale/purchase payment types may be adapters only). Add line tax snapshots, branch ownership and actor/device/session/shift provenance, carrying-value cost snapshots, stable transaction ID and atomic outbox. Replace overloaded status with contract §5 lifecycle dimensions. Add payment schedules and immutable schedule/allocation revisions before claiming installment support. All posting use-cases enforce contract §8 authorization.
