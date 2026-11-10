# Phase 7 Implementation Plan: Returns, Exchanges & Invoice Corrections Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement comprehensive returns, exchanges, and invoice cancellations/corrections: customer sales returns ("مرتجع مبيعات"), supplier purchase returns ("مرتجع مشتريات"), product exchange ("استبدال"), and invoice voiding/cancellation ("إلغاء الفاتورة") with automatic reverse stock & ledger adjustments.

**Architecture:** Layered Clean Architecture (Drift SQLite Tables -> Domain Entities & Contracts -> BLoC/Cubit State Management -> Flutter RTL Presentation). All money handled with strict integer minor units (`Money`). Atomic multi-entity database transactions with full audit logging and non-destructive invoice voiding.

**Tech Stack:** Flutter 3.35+ (Dart 3.8+), Drift SQLite 2.24+, flutter_bloc / bloc 9.0+, go_router 14.8+, get_it 8.0+, uuid 4.5+.

**Spec:** [docs/superpowers/specs/2026-09-09-phase-7-returns-exchanges-corrections-design.md](../specs/2026-09-09-phase-7-returns-exchanges-corrections-design.md)

---

## Global Constraints

- No hard delete of posted sales or purchase invoices. Cancellations update `status = 'cancelled'`, require reason, reverse stock and ledger mutations, and retain audit logs.
- All monetary values must use `Money` integer minor units (piastres / قرش) with zero floating-point math.
- Stock movements must specify correct types (`'return'`, `'purchase_return'`, `'damaged'`). Resaleable items increase `stock_levels.current_stock`; damaged items record movement without increasing salable stock.
- All multi-table updates must execute inside atomic `db.transaction(...)`.
- 100% test pass rate across all suites (`flutter test`) and 0 issues on `flutter analyze`.

---

## Proposed Tasks

### Task 1: Drift Database Tables (`ReturnsTable`, `ReturnItemsTable`) & Schema Migration
- Create `lib/core/database/tables/returns_table.dart`.
- Create `lib/core/database/tables/return_items_table.dart`.
- Add `status`, `cancellationReason`, `cancelledAt` columns to `sales_table.dart` and `purchases_table.dart`.
- Register new tables in `lib/core/database/app_database.dart` and run `dart run build_runner build --delete-conflicting-outputs`.
- Write in-memory Drift integration tests in `test/core/database/returns_tables_test.dart`.

### Task 2: Domain Layer Entities & Contracts
- Create `lib/features/returns/domain/models/return_record.dart`, `return_item_record.dart`, `return_enums.dart` (`ReturnCondition`, `RefundMethod`, `ReturnType`).
- Create `lib/features/returns/domain/models/exchange_cart.dart` (computes return total, replacement total, net delta).
- Create `lib/features/returns/domain/repositories/return_repository.dart`.
- Write domain unit tests in `test/features/returns/returns_domain_test.dart`.

### Task 3: Data Layer & Atomic Multi-Entity Repositories (TDD)
- Implement `ReturnRepositoryImpl` in `lib/features/returns/data/repositories/return_repository_impl.dart`:
  - `processSaleReturn`: Atomically creates return record, inserts return items, updates stock levels (resaleable vs damaged), issues refund (cash drawer deduction, customer balance reduction, or bank transfer), updates sale status, logs audit event.
  - `processPurchaseReturn`: Atomically creates purchase return, deducts stock, reduces supplier payable or accepts cash/bank refund, logs audit event.
  - `processExchange`: Atomically combines return logic + checkout of replacement items with net difference settlement.
  - `cancelSaleInvoice`: Atomically marks sale as cancelled, reverses sold quantities back to stock (`StockMovement` type `'adjustment'`), reverses payments/debt, logs audit event.
  - `cancelPurchaseInvoice`: Atomically marks purchase as cancelled, reverses purchased quantities out of stock, reverses payments/payables, logs audit event.
- Write repository integration tests in `test/features/returns/return_repository_test.dart`.

### Task 4: State Management (`ReturnCubit`, `ExchangeCubit`, `ReturnsListCubit`) & DI
- Create `ReturnCubit` & `ReturnState` in `lib/features/returns/presentation/cubit/`.
- Create `ExchangeCubit` & `ExchangeState` in `lib/features/returns/presentation/cubit/`.
- Create `ReturnsListCubit` & `ReturnsListState` in `lib/features/returns/presentation/cubit/`.
- Register all in `lib/core/di/injection.dart`.
- Write unit tests in `test/features/returns/returns_cubit_test.dart`.

### Task 5: Presentation Screens, Dialogs & Router Wiring (Arabic RTL)
- Create `ReturnFormScreen` (`/returns/new`):
  - Allows selecting invoice to return items from or creating an ad-hoc return.
  - Item selector with quantity, unit, price, and condition toggles ("سليم / صالح للبيع" vs "تالف").
  - Refund method picker (Cash drawer, Customer balance, Bank).
- Create `ExchangeScreen` (`/exchanges/new`):
  - Stepped/split interface: items returned + replacement items to buy + instant net delta badge.
- Create `ReturnsListScreen` (`/returns`):
  - Comprehensive history of returns with type and condition badges.
- Enhance `SaleDetailScreen` and `PurchaseDetailScreen`:
  - Add "إرجاع / استبدال" buttons and "إلغاء الفاتورة" confirmation dialog.
  - Display status badge ("مكتملة", "ملغاة", "مرتجع جزئي", "مرتجع كلي").
- Wire routes `/returns`, `/returns/new`, `/exchanges/new` in `app_router.dart`.
- Write widget tests in `test/features/returns/returns_screen_test.dart`.

### Task 6: Comprehensive Verification & Git Commit
- Run `flutter analyze` ensuring 0 warnings, 0 lints, 0 errors.
- Run `flutter test` verifying 100% test pass rate across entire project suite (170+ existing + all new tests).
- Clean Git commit.

---

## V4.3 Required Tasks: Corrections and Settlement

- Add InvoiceRevision/header/line snapshots and immutable revision chain with schema migrations.
- Implement previewInvoiceCorrection and postInvoiceCorrection with stock/value/tax/party/allocation delta bundle, approval consumption, audit and outbox in one transaction.
- Add source_invoice_item_id, original quantity scale/conversion/discount/tax/issued cost and cumulative return caps.
- Implement split ReturnSettlement and exchange credit allocation with net cash movement.
- Guard cancellation when later settlements/returns/exchanges/revisions exist, and prevent repeated reversal.
- Add correction UI preview and regression tests for paid/partially returned invoices, repeated returns, purchase return sign, rounding residues and crash/retry.
- Use separate lifecycle dimensions and canonical movement types from contract §5, replacing earlier status/movement examples.
