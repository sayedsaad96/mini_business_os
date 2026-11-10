# Phase 3 Implementation Plan: Parties Engine (Customers, Suppliers & Money Accounts)

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

Following `docs/11_FLUTTER_IMPLEMENTATION_SOP.md` (Phase 3) and `docs/superpowers/specs/2026-09-08-phase-3-parties-engine-design.md`.

## Task 1: Drift Database Tables & Schema Migration
- [ ] Create `lib/core/database/tables/customers_table.dart` (`CustomersTable`)
- [ ] Create `lib/core/database/tables/suppliers_table.dart` (`SuppliersTable`)
- [ ] Create `lib/core/database/tables/money_accounts_table.dart` (`MoneyAccountsTable`)
- [ ] Create `lib/core/database/tables/party_transactions_table.dart` (`PartyTransactionsTable`)
- [ ] Register new tables in `lib/core/database/app_database.dart`
- [ ] Run `dart run build_runner build --delete-conflicting-outputs`
- [ ] Write integration test `test/core/database/parties_tables_test.dart`

## Task 2: Domain Layer Entities & Interfaces (TDD)
- [ ] Create `Customer` entity in `lib/features/parties/domain/models/customer.dart`
- [ ] Create `Supplier` entity in `lib/features/parties/domain/models/supplier.dart`
- [ ] Create `MoneyAccount` entity in `lib/features/parties/domain/models/money_account.dart`
- [ ] Create `PartyTransaction` entity, `PartyType`, and `TransactionDirection` in `lib/features/parties/domain/models/party_transaction.dart`
- [ ] Define `PartyRepository` contract in `lib/features/parties/domain/repositories/party_repository.dart`
- [ ] Write domain unit tests in `test/features/parties/parties_domain_test.dart`

## Task 3: Data Layer & Atomic Repositories (TDD)
- [ ] Implement `PartyRepositoryImpl` in `lib/features/parties/data/repositories/party_repository_impl.dart`
- [ ] Implement atomic customer CRUD with opening balance transaction
- [ ] Implement atomic supplier CRUD with opening balance transaction
- [ ] Implement money accounts management
- [ ] Implement atomic payment/collection transaction recording with party balance and money account balance updates
- [ ] Implement `seedDefaultPartiesIfEmpty` for beachhead "عميل نقدي عام" and "درج الكاشير الرئيسي"
- [ ] Write repository integration tests in `test/features/parties/party_repository_test.dart`

## Task 4: State Management (Cubit) & DI
- [ ] Create `PartiesCubit` & `PartiesState` in `lib/features/parties/presentation/cubit/`
- [ ] Register `PartyRepository` and `PartiesCubit` in `lib/core/di/injection.dart`
- [ ] Write Cubit unit tests in `test/features/parties/parties_cubit_test.dart`

## Task 5: UI Screens, Commercial Memory & Navigation
- [ ] Create `PartiesListScreen` with tabs (العملاء، الموردين، الخزائن والحسابات) and KPI cards
- [ ] Create `CustomerFormScreen` with Arabic RTL validation, credit limit, and opening balance
- [ ] Create `SupplierFormScreen` with contact person and opening balance
- [ ] Create `PartyDetailScreen` (Commercial Memory / Statement of Account)
- [ ] Create `PaymentCollectionDialog` (قبض / دفع) with MoneyAccount selection
- [ ] Wire `/parties`, `/parties/customers/new`, `/parties/suppliers/new`, `/parties/details/:type/:id` in `lib/app/app_router.dart`
- [ ] Add interactive navigation card to `MerchantHomeScreen`
- [ ] Write widget tests in `test/features/parties/parties_screen_test.dart`

## Task 6: Comprehensive Verification & Git Commit
- [ ] Run full test suite: `flutter test`
- [ ] Run static analysis: `flutter analyze`
- [ ] Git commit all Phase 3 changes
