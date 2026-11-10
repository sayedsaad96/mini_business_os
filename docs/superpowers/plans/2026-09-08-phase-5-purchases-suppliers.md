# Phase 5 Implementation Plan: Purchases & Supplier Invoicing Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

**Goal:** Implement local-first purchasing engine with supplier invoice capture, Moving Weighted Average (MWA) inventory valuation, stock level replenishment, payment outflow, and supplier debt/payable tracking.

---

## Proposed Changes

### Database Layer (Drift 2.x)
- [NEW] `lib/core/database/tables/purchases_table.dart`: `Purchases` table for purchase invoice headers.
- [NEW] `lib/core/database/tables/purchase_items_table.dart`: `PurchaseItems` table for line items and cost snapshots.
- [NEW] `lib/core/database/tables/purchase_payments_table.dart`: `PurchasePayments` table for payment allocations.
- [MODIFY] `lib/core/database/app_database.dart`: Register new tables and execute `dart run build_runner build --delete-conflicting-outputs`.
- [NEW] `test/core/database/purchases_tables_test.dart`: In-memory Drift tests for purchase tables.

---

### Domain Layer (Purchases Engine)
- [NEW] `lib/features/purchases/domain/models/purchase_invoice.dart`: `PurchaseInvoice`, `PurchasePaymentStatus`, `PurchasePaymentTerms`.
- [NEW] `lib/features/purchases/domain/models/purchase_item.dart`: `PurchaseItem` with base unit calculation and MWA cost evaluation.
- [NEW] `lib/features/purchases/domain/models/purchase_payment.dart`: `PurchasePayment` entity.
- [NEW] `lib/features/purchases/domain/models/purchase_cart.dart`: Cart engine for incoming purchase invoices with line items and subtotal/total calculations.
- [NEW] `lib/features/purchases/domain/repositories/purchase_repository.dart`: `PurchaseRepository` interface contract.
- [NEW] `test/features/purchases/purchases_domain_test.dart`: Unit tests for domain models, MWA cost recalculation, and purchase cart math.

---

### Data Layer (Atomic Repository)
- [NEW] `lib/features/purchases/data/repositories/purchase_repository_impl.dart`:
  - `receivePurchase`: Atomic `db.transaction(...)` updating:
    1. Sequential invoice number generation (`PUR-0001`).
    2. Insert `purchases` record.
    3. Insert `purchase_items` with MWA cost snapshots.
    4. Update `stock_levels` (inflow + MWA averageCost update + lastCost).
    5. Append immutable `stock_movements` (`movementType: 'purchase'`).
    6. Update `products` table (`purchaseCost = newAverageCost`).
    7. Deduct paid amounts from target `money_accounts` (cash outflow) and insert `purchase_payments`.
    8. If `remainingAmount > 0`, update supplier `currentBalance` (+ payable) and append `party_transactions` (`credit`, type `invoice`).
    9. Insert `audit_logs` record.
  - `getPurchases`, `getPurchaseById`, `getPurchaseItems`, `getPurchasePayments`, `generateNextInvoiceNumber`.
- [NEW] `test/features/purchases/purchase_repository_test.dart`: Integration tests for atomic purchase checkout.

---

### State Management & Dependency Injection
- [NEW] `lib/features/purchases/presentation/cubit/purchase_form_cubit.dart` & `purchase_form_state.dart`:
  - Handles active purchase invoice lines, supplier selection, cost entry, packaging multiplier, payment allocation, and submission.
- [NEW] `lib/features/purchases/presentation/cubit/purchases_cubit.dart` & `purchases_state.dart`:
  - Purchase invoices listing, date filters, supplier filters, and detail inspection.
- [MODIFY] `lib/core/di/injection.dart`: Register `PurchaseRepository`, `PurchaseFormCubit`, and `PurchasesCubit`.
- [NEW] `test/features/purchases/purchase_form_cubit_test.dart` & `test/features/purchases/purchases_cubit_test.dart`: Cubit tests.

---

### Presentation Layer & Navigation
- [NEW] `lib/features/purchases/presentation/screens/purchase_form_screen.dart`:
  - New purchase invoice editor: Supplier picker, supplier invoice number, items table (product, unit, qty, unit cost, line total), financial summary, and payment mode selector (Cash, Credit, Split).
- [NEW] `lib/features/purchases/presentation/screens/purchases_list_screen.dart`:
  - Purchases history, search by invoice number or supplier, date filters, and status badges.
- [NEW] `lib/features/purchases/presentation/screens/purchase_detail_screen.dart`:
  - Full purchase invoice review with item breakdown, previous vs new MWA cost, and payments list.
- [MODIFY] `lib/app/app_router.dart`:
  - Register `/purchases`, `/purchases/new`, and `/purchases/:id`.
  - Wire the primary Home Action "اشتريت" to `/purchases/new`.
- [NEW] `test/features/purchases/purchases_screen_test.dart`: Widget tests.

---

## Verification Plan

### Automated Tests
- `flutter test test/core/database/purchases_tables_test.dart`
- `flutter test test/features/purchases/purchases_domain_test.dart`
- `flutter test test/features/purchases/purchase_repository_test.dart`
- `flutter test test/features/purchases/purchase_form_cubit_test.dart`
- `flutter test test/features/purchases/purchases_cubit_test.dart`
- `flutter test test/features/purchases/purchases_screen_test.dart`
- Full regression check: `flutter test` (all 121+ tests must pass)
- Static analysis: `flutter analyze` (0 issues)
