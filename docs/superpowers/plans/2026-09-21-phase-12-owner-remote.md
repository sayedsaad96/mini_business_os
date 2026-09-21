# Phase 12: Owner Remote Experience & Decision Inbox Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the Phase 12 Owner Remote Experience & Decision Inbox: consolidated multi-branch pulse metrics, decision inbox for pending staff exceptions with PIN security for sensitive actions, data freshness tracking, and seamless mode switching.

**Architecture:** Clean layered architecture inside `lib/features/owner/`: domain models & repository contracts, data repository querying Drift tables and enqueuing atomic sync events, `OwnerPulseCubit` and `DecisionInboxCubit`, and responsive Flutter UI shell with adaptive navigation.

**Tech Stack:** Flutter, Dart, Drift (SQLite), flutter_bloc, get_it, uuid.

**Spec:** `docs/superpowers/specs/2026-09-21-phase-12-owner-remote-design.md`

## Global Constraints

- Zero floating-point math: all monetary amounts use integer minor units (piasters/cents).
- Clean architecture: Domain layer has zero Flutter/Drift dependencies.
- Atomic sync: All decision approvals/rejections must update the database and enqueue a `sync_outbox` event in the same transaction.
- RTL first: All UI components are designed Arabic-first with `AppTheme` styling.
- Non-destructive owner boundary (`FR-033`): Owner shell does not directly edit inventory or posted invoices.

---

### Task 1: Domain Layer (Models & Repository Contract)

**Files:**
- Create: `lib/features/owner/domain/models/data_freshness.dart`
- Create: `lib/features/owner/domain/models/branch_pulse_summary.dart`
- Create: `lib/features/owner/domain/models/owner_pulse_metrics.dart`
- Create: `lib/features/owner/domain/models/decision_item.dart`
- Create: `lib/features/owner/domain/repositories/owner_remote_repository.dart`
- Test: `test/features/owner/owner_domain_test.dart`

**Interfaces:**
- Produces: `DataFreshness`, `BranchPulseSummary`, `OwnerPulseMetrics`, `DecisionCategory`, `DecisionStatus`, `DecisionItem`, `OwnerRemoteRepository`.

- [ ] **Step 1: Write the failing domain unit tests**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement domain models and repository interface**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 1**

---

### Task 2: Data Layer (OwnerRemoteRepositoryImpl & Multi-Branch Aggregation)

**Files:**
- Create: `lib/features/owner/data/repositories/owner_remote_repository_impl.dart`
- Test: `test/features/owner/owner_repository_test.dart`

**Interfaces:**
- Consumes: `AppDatabase`, `StaffAuthService`, `SyncRepository`, `OwnerRemoteRepository`.
- Produces: `OwnerRemoteRepositoryImpl`.

- [ ] **Step 1: Write the failing repository tests**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement `OwnerRemoteRepositoryImpl` with Drift aggregation, atomic outbox enqueuing, and PIN verification**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 2**

---

### Task 3: State Management (OwnerPulseCubit & DecisionInboxCubit) & DI Registration

**Files:**
- Create: `lib/features/owner/presentation/cubit/owner_pulse_state.dart`
- Create: `lib/features/owner/presentation/cubit/owner_pulse_cubit.dart`
- Create: `lib/features/owner/presentation/cubit/decision_inbox_state.dart`
- Create: `lib/features/owner/presentation/cubit/decision_inbox_cubit.dart`
- Modify: `lib/core/di/injection.dart`
- Test: `test/features/owner/owner_cubits_test.dart`

**Interfaces:**
- Consumes: `OwnerRemoteRepository`.
- Produces: `OwnerPulseCubit`, `DecisionInboxCubit`.

- [ ] **Step 1: Write the failing cubit tests**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement `OwnerPulseCubit`, `DecisionInboxCubit`, and register in `injection.dart`**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 3**

---

### Task 4: Presentation Layer - Owner Pulse & Branch Summaries

**Files:**
- Create: `lib/features/owner/presentation/widgets/data_freshness_badge.dart`
- Create: `lib/features/owner/presentation/widgets/owner_pulse_view.dart`
- Create: `lib/features/owner/presentation/widgets/owner_branches_view.dart`
- Test: `test/features/owner/owner_pulse_view_test.dart`

**Interfaces:**
- Consumes: `OwnerPulseCubit`, `OwnerPulseState`.
- Produces: `DataFreshnessBadge`, `OwnerPulseView`, `OwnerBranchesView`.

- [ ] **Step 1: Write the failing widget tests for Pulse View and Freshness Badge**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement `DataFreshnessBadge`, `OwnerPulseView`, and `OwnerBranchesView`**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 4**

---

### Task 5: Presentation Layer - Decision Inbox & PIN Confirmation Dialog

**Files:**
- Create: `lib/features/owner/presentation/widgets/owner_pin_confirm_dialog.dart`
- Create: `lib/features/owner/presentation/widgets/decision_inbox_view.dart`
- Test: `test/features/owner/decision_inbox_view_test.dart`

**Interfaces:**
- Consumes: `DecisionInboxCubit`, `DecisionInboxState`, `OwnerRemoteRepository`.
- Produces: `OwnerPinConfirmDialog`, `DecisionInboxView`.

- [ ] **Step 1: Write the failing widget tests for Decision Inbox & PIN Confirmation**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement `OwnerPinConfirmDialog` and `DecisionInboxView` with routine vs sensitive actions**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 5**

---

### Task 6: Presentation Layer - Shell Navigation, Mode Switcher & App Router Integration

**Files:**
- Create: `lib/features/owner/presentation/widgets/app_mode_switcher.dart`
- Create: `lib/features/owner/presentation/widgets/owner_shell_screen.dart`
- Modify: `lib/app/app_router.dart`
- Test: `test/features/owner/owner_shell_test.dart`

**Interfaces:**
- Consumes: `OwnerShellScreen`, `AppModeSwitcher`.
- Produces: Integrated routes `/owner` and `/owner/decisions`, AppBar mode switcher in `MerchantHomeScreen`.

- [ ] **Step 1: Write the failing widget test for OwnerShellScreen and router navigation**
- [ ] **Step 2: Run test to confirm failure**
- [ ] **Step 3: Implement `AppModeSwitcher`, `OwnerShellScreen`, and register routes in `app_router.dart`**
- [ ] **Step 4: Run tests to confirm passing**
- [ ] **Step 5: Git commit Task 6**

---

### Task 7: Comprehensive Verification & Git Commit

**Files:**
- Modify: `task.md`
- Modify: `walkthrough.md`

- [ ] **Step 1: Run static analysis `dart analyze lib/ test/features/owner/`**
- [ ] **Step 2: Run full test suite `flutter test` across all features**
- [ ] **Step 3: Update documentation and walkthrough**
- [ ] **Step 4: Git commit Phase 12 completion**
