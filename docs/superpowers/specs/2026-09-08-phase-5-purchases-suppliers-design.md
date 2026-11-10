# Phase 5 Design Specification: Purchases & Supplier Invoicing Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

**Date:** 2026-09-08  
**Author:** Antigravity / Senior Flutter Architect  
**Status:** Approved for Implementation  
**Target:** Local-First Purchases Engine, Supplier Invoicing, MWA Inventory Valuation, Stock Inflow, and Payables Tracking

---

## 1. Objectives & Business Requirements

In accordance with PRD (FR-007, FR-008, FR-011, BR-002, BR-004), SOP Section 10, and Document 08 (`08_INVENTORY_PRICING_ENGINE.md`):
1. **Local-First Purchase Processing:** Fast, responsive purchasing interface tailored for small Egyptian merchants receiving shipments from suppliers and wholesalers.
2. **Atomic Multi-Entity Purchase Execution:**
   - Inward inventory mutation with exact fixed-scale quantity (`Quantity`).
   - Moving Weighted Average (MWA) unit cost recalculation and last purchase cost updating.
   - Cash outflow from target money accounts (cash drawers, bank accounts, InstaPay, e-wallets) for paid amounts.
   - Full purchase liability credit plus separate supplier payment debits and allocations; remaining payable is derived, never posted a second time.
   - Append-only `AuditLogs` entry generation.
3. **Packaging Unit Ingestion:** Support purchasing in bulk units (e.g. carton of 24 pieces, spool of 1000 meters) with automatic conversion to base inventory units.
4. **Supplier Terms & Due Dates:** Support immediate cash payment, credit (آجل), and payment terms (`net_7`, `net_15`, `net_30`, `net_60`, `custom`) with due dates.
5. **Arabic RTL-First Interface:** Responsive purchase screen, supplier selection, purchase item lines editor, payment allocation, and purchase invoice viewer.

---

## 2. Mathematical Foundation: Moving Weighted Average (MWA) Costing

Quantities are rawValue / scale, never rawValue alone. Use the carrying-value algorithm in contract §2. Normalize both quantities to the same base scale S. Let q be existing raw quantity, n incoming raw quantity, V existing inventory value and T capitalized incoming line cost in integer accounting precision:

- newQuantityRaw = q + n
- newInventoryValue = V + T
- averageCostPerBaseUnit = (V + T) * S / (q + n), retained as a rational/derived value
- incomingCostPerBaseUnit = T * S / n

No division by raw quantity without its scale. Keep sub-piastre cost precision and allocate final residues. A 1.5m purchase for 150 EGP costs 100 EGP/m; a 100-piece pack for 0.50 EGP costs 0.005 EGP/piece. Reject negative tracked inventory in MVP; do not reset average cost to hide negative-stock valuation. Branch inventory value is authoritative; Product.purchaseCost is a display reference only. Add inventoryValue and accounting precision metadata to the stock schema, and retain issued cost/value snapshots on movements.

---

## 3. Database Schema Design (Drift 2.x)

### 3.1 `Purchases` Table
```dart
@DataClassName('PurchaseEntry')
class Purchases extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get invoiceNumber => text()(); // e.g. "PUR-0001"
  TextColumn get supplierInvoiceNumber => text().nullable()(); // Supplier paper invoice number
  TextColumn get supplierId => text().references(Suppliers, #id)();
  IntColumn get subtotal => integer()(); // minor units
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  IntColumn get taxAmount => integer().withDefault(const Constant(0))();
  IntColumn get totalAmount => integer()(); // subtotal - discount + tax
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  IntColumn get remainingAmount => integer().withDefault(const Constant(0))();
  TextColumn get paymentStatus => text().withDefault(const Constant('paid'))(); // paid, partially_paid, unpaid
  TextColumn get paymentTerms => text().withDefault(const Constant('immediate'))(); // immediate, net_7, net_15, net_30, net_60, custom
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('received'))(); // received, ordered, cancelled
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

### 3.2 `PurchaseItems` Table
```dart
@DataClassName('PurchaseItemEntry')
class PurchaseItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text().references(Purchases, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()(); // snapshot
  TextColumn get unitId => text().references(Units, #id)();
  TextColumn get unitName => text()(); // snapshot
  IntColumn get quantityValue => integer()(); // fixed scale raw value
  IntColumn get quantityScale => integer()();
  IntColumn get baseUnitMultiplier => integer().withDefault(const Constant(1))();
  IntColumn get unitCost => integer()(); // minor units snapshot
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  IntColumn get totalCost => integer()(); // minor units (qty * unitCost - discount)
  IntColumn get previousAverageCost => integer().withDefault(const Constant(0))();
  IntColumn get newAverageCost => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

### 3.3 `PurchasePayments` Table
```dart
@DataClassName('PurchasePaymentEntry')
class PurchasePayments extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get purchaseId => text().references(Purchases, #id)();
  TextColumn get moneyAccountId => text().references(MoneyAccounts, #id)();
  IntColumn get amount => integer()(); // minor units
  TextColumn get paymentMethod => text()(); // cash, bank_transfer, instapay, wallet, cheque, other
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

---

## 4. Architecture & Module Structure

```
lib/
├── core/database/
│   ├── tables/
│   │   ├── purchases_table.dart
│   │   ├── purchase_items_table.dart
│   │   └── purchase_payments_table.dart
│   └── app_database.dart (register tables & re-run build_runner)
└── features/purchases/
    ├── domain/
    │   ├── models/
    │   │   ├── purchase_invoice.dart
    │   │   ├── purchase_item.dart
    │   │   ├── purchase_payment.dart
    │   │   └── purchase_cart.dart
    │   └── repositories/
    │       └── purchase_repository.dart
    ├── data/
    │   └── repositories/
    │       └── purchase_repository_impl.dart
    └── presentation/
        ├── cubit/
        │   ├── purchase_form_cubit.dart
        │   ├── purchase_form_state.dart
        │   ├── purchases_cubit.dart
        │   └── purchases_state.dart
        ├── screens/
        │   ├── purchase_form_screen.dart
        │   ├── purchases_list_screen.dart
        │   └── purchase_detail_screen.dart
        └── dialogs/
            └── purchase_payment_dialog.dart
```

---

## 5. Verification Plan

1. **Unit & Math Tests:**
   - MWA recalculation under discrete, fractional, and negative stock scenarios.
   - Bulk multiplier cost conversion ($5 \text{ boxes} \times 12 = 60 \text{ units}$).
2. **Repository Integration Tests (SQLite in-memory):**
   - Atomic checkout of cash purchases, credit purchases, and multi-payment purchases.
   - Verification of stock inflow, stock movements (`purchase`), money account balance decrease, supplier payable increase, and audit log.
3. **Cubit Tests:**
   - `PurchaseFormCubit`: Adding products, updating costs, applying line discounts, selecting suppliers, and submitting purchase invoices.
   - `PurchasesCubit`: Fetching purchase history, filtering by supplier and date range.
4. **Widget Tests:**
   - Navigation from Home Shell "اشتريت" to `/purchases/new`.
   - Adding items, entering cost, supplier selection, and saving invoice.

---

## V4.3 Schema Completion Before Implementation

Replace invoice-specific payment storage with common Payment/PaymentAllocation contracts (legacy sale/purchase payment types may be adapters only). Add line tax snapshots, branch ownership and actor/device/session/shift provenance, carrying-value cost snapshots, stable transaction ID and atomic outbox. Replace overloaded status with contract §5 lifecycle dimensions. Add payment schedules and immutable schedule/allocation revisions before claiming installment support. All posting use-cases enforce contract §8 authorization.
