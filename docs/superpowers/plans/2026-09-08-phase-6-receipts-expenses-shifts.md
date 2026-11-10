# Phase 6 Implementation Plan: Receipts, Disbursements, Operating Expenses, Internal Transfers & Cash Drawer Reconciliation

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement local-first financial workflows: customer collection voucher ("قبضت"), supplier disbursement voucher ("دفعت"), operational expenses engine ("صرفت"), internal money transfers, cash drawer shift reconciliation, and live Owner Pulse dashboard integration.

**Architecture:** Layered Clean Architecture (Drift SQLite Tables -> Domain Entities & Repositories -> BLoC/Cubit State Management -> Flutter RTL Presentation). All currency handled strictly with integer minor units (`Money`). Atomic multi-entity database transactions with full audit logging.

**Tech Stack:** Flutter 3.35+ (Dart 3.8+), Drift SQLite 2.24+, flutter_bloc / bloc 9.0+, go_router 14.8+, get_it 8.0+, uuid 4.5+.

**Spec:** [docs/superpowers/specs/2026-09-08-phase-6-receipts-expenses-shifts-design.md](../specs/2026-09-08-phase-6-receipts-expenses-shifts-design.md)

---

## Global Constraints

- All currency amounts must use the `Money` primitive in minor units (piastres / قرش). Never use binary floating point (`double`) for stored or calculated balances.
- All database state mutations affecting money accounts, customer/supplier ledgers, expenses, transfers, or shifts must execute inside `db.transaction(...)`.
- Arabic RTL UI text must respect Egyptian commercial terminology ("ليا", "عليا", "قبضت", "دفعت", "صرفت", "عجز", "زيادة").
- 100% test pass rate across all suites (`flutter test`) and 0 issues on `flutter analyze`.

---

## Proposed Tasks

### Task 1: Drift Database Tables (`ExpensesTable`, `MoneyTransfersTable`, `CashShiftsTable`) & Code Generation
- Create `lib/core/database/tables/expenses_table.dart`.
- Create `lib/core/database/tables/money_transfers_table.dart`.
- Create `lib/core/database/tables/cash_shifts_table.dart`.
- Register new tables in `lib/core/database/app_database.dart` and run `dart run build_runner build --delete-conflicting-outputs`.
- Write in-memory Drift integration tests in `test/core/database/financial_tables_test.dart`.

### Task 2: Domain Layer Entities & Contracts (Expenses, Shifts, Transfers)
- Create `lib/features/expenses/domain/models/expense.dart` and `expense_category.dart`.
- Create `lib/features/expenses/domain/repositories/expense_repository.dart`.
- Create `lib/features/shifts/domain/models/cash_shift.dart` and `shift_summary.dart`.
- Create `lib/features/shifts/domain/repositories/shift_repository.dart`.
- Create `lib/features/parties/domain/models/money_transfer.dart`.
- Add `transferMoney` and `getMoneyTransfers` contracts to `PartyRepository`.
- Write domain unit tests in `test/features/expenses/expenses_domain_test.dart` and `test/features/shifts/shifts_domain_test.dart`.

### Task 3: Data Layer & Atomic Multi-Entity Repositories (TDD)
- Implement `ExpenseRepositoryImpl` in `lib/features/expenses/data/repositories/expense_repository_impl.dart` (atomic account deduction + expense record + audit log).
- Implement `ShiftRepositoryImpl` in `lib/features/shifts/data/repositories/shift_repository_impl.dart` (shift opening, real-time live calculation of expected cash across sales, collections, disbursements, expenses, and transfers, and closing with variance calculation).
- Implement `transferMoney` and `getMoneyTransfers` in `lib/features/parties/data/repositories/party_repository_impl.dart` (atomic source deduction + destination addition + audit log).
- Write repository integration tests in `test/features/expenses/expense_repository_test.dart` and `test/features/shifts/shift_repository_test.dart`.

### Task 4: State Management (`ReceiptVoucherCubit`, `DisbursementVoucherCubit`, `ExpenseFormCubit`, `ExpensesListCubit`, `ShiftCubit`) & DI
- Create `ReceiptVoucherCubit` & `ReceiptVoucherState` (for "قبضت").
- Create `DisbursementVoucherCubit` & `DisbursementVoucherState` (for "دفعت").
- Create `ExpenseFormCubit`, `ExpenseFormState`, `ExpensesListCubit`, `ExpensesListState` (for "صرفت").
- Create `ShiftCubit` & `ShiftState` (for cash drawer opening, live metrics, and closing reconciliation).
- Register all repositories and cubits in `lib/core/di/injection.dart`.
- Write unit tests for cubits in `test/features/expenses/expense_cubits_test.dart` and `test/features/shifts/shift_cubit_test.dart`.

### Task 5: Presentation Screens, Dialogs & Router Wiring (Arabic RTL)
- Create `ReceiptVoucherScreen` (`/receipts/new`) for "قبضت".
- Create `DisbursementVoucherScreen` (`/disbursements/new`) for "دفعت".
- Create `ExpenseFormScreen` (`/expenses/new`) and `ExpensesListScreen` (`/expenses`) for "صرفت".
- Create `CashShiftScreen` (`/shifts`) for drawer shift operations and variance reconciliation.
- Create `MoneyTransferDialog` in money accounts section.
- Wire routes and primary action buttons in `lib/app/app_router.dart`:
  - "قبضت" -> `/receipts/new`
  - "دفعت" -> `/disbursements/new`
  - "صرفت" -> `/expenses/new`
  - Add drawer / shift quick access.
- Wire `MerchantHomeScreen` Owner Pulse cards to compute live metrics from local SQLite database.
- Write screen/widget tests in `test/features/expenses/expenses_screen_test.dart` and `test/features/shifts/shifts_screen_test.dart`.

### Task 6: Comprehensive Verification & Git Commit
- Run full automated test suite (`flutter test`) - all 149+ tests plus new tests passing.
- Run `flutter analyze` ensuring 0 warnings, 0 lints, 0 errors.
- Commit all changes cleanly.

---

## V4.3 Cash Ledger Completion

Replace manual category sums with MoneyAccountMovement filtering by drawer/shift. Include cash customer refunds and cash paid at purchase checkout, besides later supplier disbursements; each movement counted once. Shift stores money_account_id and all cash-originating documents/movements store shift_id. Opening counted cash is a snapshot, not a second deposit. Staff switch closes the prior shift. Above-limit variance uses close_pending_approval and freezes further drawer posting. Test all cash paths, both signs of variance, transfers and no double counting against contract §7.
