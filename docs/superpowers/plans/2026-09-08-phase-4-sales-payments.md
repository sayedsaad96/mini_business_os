# Phase 4 Implementation Plan: Sales & Payments Engine (Invoicing, Multi-Payment, Drawer Integration & Offline POS)

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

Following `docs/11_FLUTTER_IMPLEMENTATION_SOP.md` (Phase 4) and `docs/superpowers/specs/2026-09-08-phase-4-sales-payments-design.md`.

## Task 1: Drift Database Tables & Schema Migration
- [ ] Create `lib/core/database/tables/sales_table.dart` (`SalesTable`)
- [ ] Create `lib/core/database/tables/sale_items_table.dart` (`SaleItemsTable`)
- [ ] Create `lib/core/database/tables/payments_table.dart` (`PaymentsTable`)
- [ ] Register new tables in `lib/core/database/app_database.dart`
- [ ] Run `dart run build_runner build --delete-conflicting-outputs`
- [ ] Write integration test `test/core/database/sales_tables_test.dart`

## Task 2: Domain Layer Entities, Cart Engine & Interfaces (TDD)
- [ ] Create `SaleInvoice` & `PaymentStatus` in `lib/features/sales/domain/models/sale_invoice.dart`
- [ ] Create `SaleItem` in `lib/features/sales/domain/models/sale_item.dart`
- [ ] Create `SalePayment` & `PaymentMethod` in `lib/features/sales/domain/models/sale_payment.dart`
- [ ] Create `Cart` & `CartItem` in `lib/features/sales/domain/models/cart.dart`
- [ ] Define `SaleRepository` contract in `lib/features/sales/domain/repositories/sale_repository.dart`
- [ ] Write domain unit tests in `test/features/sales/sales_domain_test.dart`

## Task 3: Data Layer & Atomic Multi-Entity Checkout Repository (TDD)
- [ ] Implement `SaleRepositoryImpl` in `lib/features/sales/data/repositories/sale_repository_impl.dart`
- [ ] Implement atomic checkout transaction:
  - Persist `sale` header & `sale_items`.
  - Persist `payments` and update target `MoneyAccount` balances (+inflow).
  - Update customer `currentBalance` (+debt) and append `PartyTransaction` (`sale_invoice`) if credit/remaining due.
  - Deduct stock levels in base units and append immutable `StockMovement` of type `sale`.
  - Append to `AuditLogsTable`.
- [ ] Implement `getSales`, `getSaleById`, `getSaleItems`, `getSalePayments`, and `generateNextInvoiceNumber`.
- [ ] Write repository integration tests in `test/features/sales/sale_repository_test.dart`

## Task 4: State Management (Cubits) & DI
- [ ] Create `PosCubit` & `PosState` (managing active cart, barcode scanning, customer selection, fast checkout) in `lib/features/sales/presentation/cubit/pos_cubit.dart`
- [ ] Create `SalesCubit` & `SalesState` (invoice history, date filtering, detail inspection) in `lib/features/sales/presentation/cubit/sales_cubit.dart`
- [ ] Register `SaleRepository`, `PosCubit`, and `SalesCubit` in `lib/core/di/injection.dart`
- [ ] Write Cubit unit tests in `test/features/sales/pos_cubit_test.dart` and `test/features/sales/sales_cubit_test.dart`

## Task 5: POS Screen, Checkout Dialog & Invoicing UI
- [ ] Create `PosScreen` (Arabic RTL, responsive desktop 2-pane / mobile cart bar, product grid, barcode search, ticket item management)
- [ ] Create `SaleCheckoutDialog` (Quick cash 1-tap, change calculator, full credit, and multi-payment split rows)
- [ ] Create `SaleDetailScreen` (Clean printable thermal receipt format, itemized breakdown, payment allocations)
- [ ] Create `SalesListScreen` (Sales history, search by invoice # / customer, date filters, sales KPI summary)
- [ ] Wire routes `/pos`, `/sales`, `/sales/:id` in `lib/app/app_router.dart`
- [ ] Add prominent "نقطة البيع والكاشير (POS)" and "سجل المبيعات والفواتير" action cards to `MerchantHomeScreen`
- [ ] Write widget tests in `test/features/sales/pos_screen_test.dart`

## Task 6: Comprehensive Verification & Git Commit
- [ ] Run full test suite: `flutter test`
- [ ] Run static analysis: `flutter analyze`
- [ ] Update `task.md` and `walkthrough.md`
- [ ] Git commit Phase 4 changes
