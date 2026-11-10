# Phase 8: Roles, Staff Permissions & Approval Engine Implementation Plan

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a robust, policy-driven security, role management, and in-place manager override engine supporting fast 4-digit PIN staff switching, limit-based quantitative approvals, solo operator bypass, and immutable audit logging.

**Architecture:** Clean Architecture with Drift SQLite persistence, domain-driven quantitative policy limit evaluation (`ApprovalService`), active operational staff session management (`StaffAuthService`), reactive Bloc/Cubit state management, and ergonomic Arabic RTL modals (`ManagerOverrideDialog`, `StaffSwitchDialog`).

**Tech Stack:** Flutter, Dart, Drift (SQLite), Bloc/Cubit, GetIt, adaptive KDF with protected device secret.

**Spec:** [`docs/superpowers/specs/2026-09-09-phase-8-roles-approvals-engine-design.md`](../specs/2026-09-09-phase-8-roles-approvals-engine-design.md)

## Global Constraints
- Zero-Float Policy: All money values represented using `Money` (integer cents) and percentages using integer scales.
- Arabic-First RTL Layout: All UI text in natural, professional Egyptian Arabic terminology.
- Solo Operator Rule: Active user with role `owner` never triggers self-approval or limit interruptions.
- Offline-First: All PIN validations, limit evaluations, and overrides occur locally on SQLite without network roundtrips.
- Immutable Audit Trail: Every override or approval request is recorded with timestamps, user IDs, and reasons.

---

### Task 1: Database Layer & Drift Tables

**Files:**
- Modify: `lib/core/database/tables/users_table.dart`
- Create: `lib/core/database/tables/policy_limits_table.dart`
- Create: `lib/core/database/tables/approval_requests_table.dart`
- Modify: `lib/core/database/app_database.dart`
- Test: `test/core/database/roles_approvals_tables_test.dart`

**Interfaces:**
- Produces: `PolicyLimitsTable`, `ApprovalRequestsTable`, and updated `UsersTable` in `AppDatabase`.

- [ ] **Step 1: Write failing database tests**
Create `test/core/database/roles_approvals_tables_test.dart` asserting table insertion, branch association on users, and query filtering.

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/core/database/roles_approvals_tables_test.dart`
Expected: Compilation failure (tables not yet declared).

- [ ] **Step 3: Implement database tables & code generation**
Update `users_table.dart`, create `policy_limits_table.dart` and `approval_requests_table.dart`, register in `app_database.dart`, and run `dart run build_runner build --delete-conflicting-outputs`.

- [ ] **Step 4: Run test to verify it passes**
Run: `flutter test test/core/database/roles_approvals_tables_test.dart`
Expected: All tests pass.

- [ ] **Step 5: Commit**
```bash
git add lib/core/database/ test/core/database/
git commit -m "feat: add policy limits and approval requests drift tables"
```

---

### Task 2: Domain Layer Entities, Value Objects & Contracts

**Files:**
- Create: `lib/features/auth/domain/models/user_role.dart`
- Create: `lib/features/auth/domain/models/user_profile.dart`
- Create: `lib/features/auth/domain/models/policy_limit.dart`
- Create: `lib/features/auth/domain/models/approval_action.dart`
- Create: `lib/features/auth/domain/models/approval_evaluation.dart`
- Create: `lib/features/auth/domain/models/approval_log_entry.dart`
- Create: `lib/features/auth/domain/repositories/staff_repository.dart`
- Create: `lib/features/auth/domain/repositories/policy_repository.dart`
- Create: `lib/features/auth/domain/repositories/approval_repository.dart`
- Create: `lib/features/auth/domain/services/approval_service.dart`
- Create: `lib/features/auth/domain/services/staff_auth_service.dart`
- Test: `test/features/auth/roles_approvals_domain_test.dart`

**Interfaces:**
- Consumes: Core `Money`, Drift database models.
- Produces: Domain contracts and entities for staff authentication and approvals.

- [ ] **Step 1: Write failing domain unit tests**
Create `test/features/auth/roles_approvals_domain_test.dart` verifying `UserRole` serialization/display, `PolicyLimit.defaultsFor()`, `ApprovalAction`, and evaluation result variants.

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/features/auth/roles_approvals_domain_test.dart`
Expected: Compilation failure (entities not yet created).

- [ ] **Step 3: Implement domain models & contracts**
Create the domain entities, value objects, and repository/service abstract contracts.

- [ ] **Step 4: Run test to verify it passes**
Run: `flutter test test/features/auth/roles_approvals_domain_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/features/auth/domain/ test/features/auth/roles_approvals_domain_test.dart
git commit -m "feat: implement roles, policies and approvals domain contracts"
```

---

### Task 3: Data Layer Implementations & Services Logic

**Files:**
- Create: `lib/features/auth/data/repositories/staff_repository_impl.dart`
- Create: `lib/features/auth/data/repositories/policy_repository_impl.dart`
- Create: `lib/features/auth/data/repositories/approval_repository_impl.dart`
- Create: `lib/features/auth/data/services/staff_auth_service_impl.dart`
- Create: `lib/features/auth/data/services/approval_service_impl.dart`
- Test: `test/features/auth/approval_service_test.dart`
- Test: `test/features/auth/staff_repository_test.dart`

**Interfaces:**
- Consumes: Domain contracts, Drift `AppDatabase`.
- Produces: Fully functional `ApprovalServiceImpl` and `StaffAuthServiceImpl`.

- [ ] **Step 1: Write failing service & repository tests**
Test rule evaluation (within limit allowed, above limit requires manager, above manager requires owner, solo operator owner bypass, emergency cap), and staff PIN verification.

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/features/auth/approval_service_test.dart`
Expected: Compilation failure.

- [ ] **Step 3: Implement repositories & services**
Implement `StaffRepositoryImpl` (with adaptive KDF PIN verification), `PolicyRepositoryImpl` with role defaults, `ApprovalRepositoryImpl`, `StaffAuthServiceImpl` (session state and PIN check), and `ApprovalServiceImpl` (rule engine).

- [ ] **Step 4: Run tests to verify they pass**
Run: `flutter test test/features/auth/approval_service_test.dart test/features/auth/staff_repository_test.dart`
Expected: All tests pass.

- [ ] **Step 5: Commit**
```bash
git add lib/features/auth/data/ test/features/auth/
git commit -m "feat: implement staff, policy and approval services"
```

---

### Task 4: State Management (Cubits) & Dependency Injection

**Files:**
- Create: `lib/features/auth/presentation/cubit/staff_auth_cubit.dart`
- Create: `lib/features/auth/presentation/cubit/staff_auth_state.dart`
- Create: `lib/features/auth/presentation/cubit/staff_management_cubit.dart`
- Create: `lib/features/auth/presentation/cubit/staff_management_state.dart`
- Create: `lib/features/auth/presentation/cubit/policy_settings_cubit.dart`
- Create: `lib/features/auth/presentation/cubit/policy_settings_state.dart`
- Create: `lib/features/auth/presentation/cubit/approval_audit_cubit.dart`
- Create: `lib/features/auth/presentation/cubit/approval_audit_state.dart`
- Modify: `lib/core/di/injection.dart`
- Test: `test/features/auth/staff_cubit_test.dart`

**Interfaces:**
- Consumes: `StaffRepository`, `PolicyRepository`, `ApprovalRepository`, `StaffAuthService`, `ApprovalService`.
- Produces: UI state streams and DI registration.

- [ ] **Step 1: Write failing Cubit tests**
Test `StaffAuthCubit` switching user, locking session, verifying PIN, and state transitions.

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/features/auth/staff_cubit_test.dart`
Expected: Compilation failure.

- [ ] **Step 3: Implement Cubits & register in DI**
Implement `StaffAuthCubit`, `StaffManagementCubit`, `PolicySettingsCubit`, `ApprovalAuditCubit` and register factories in `lib/core/di/injection.dart`.

- [ ] **Step 4: Run test to verify it passes**
Run: `flutter test test/features/auth/staff_cubit_test.dart`
Expected: All tests pass.

- [ ] **Step 5: Commit**
```bash
git add lib/features/auth/presentation/cubit/ lib/core/di/injection.dart test/features/auth/staff_cubit_test.dart
git commit -m "feat: implement staff and approval cubits with DI registration"
```

---

### Task 5: Presentation Components, Screens & Module Interceptor Wiring

**Files:**
- Create: `lib/features/auth/presentation/widgets/active_staff_badge.dart`
- Create: `lib/features/auth/presentation/dialogs/staff_switch_dialog.dart`
- Create: `lib/features/auth/presentation/dialogs/manager_override_dialog.dart`
- Create: `lib/features/auth/presentation/screens/staff_management_screen.dart`
- Create: `lib/features/auth/presentation/screens/policy_settings_screen.dart`
- Create: `lib/features/auth/presentation/screens/approval_audit_screen.dart`
- Modify: `lib/app/app_router.dart`
- Modify: `lib/features/sales/presentation/screens/pos_screen.dart` (discount limit interceptor)
- Modify: `lib/features/sales/presentation/screens/sale_detail_screen.dart` (cancellation manager override)
- Modify: `lib/features/returns/presentation/screens/return_form_screen.dart` (refund limit interceptor)
- Modify: `lib/features/shifts/presentation/screens/cash_shift_screen.dart` (variance deficit interceptor)
- Test: `test/features/auth/roles_approvals_screen_test.dart`

**Interfaces:**
- Consumes: All auth cubits, POS/Sales/Returns/Shifts screens.
- Produces: Interactive Arabic RTL staff switching and on-the-spot manager approval flow.

- [ ] **Step 1: Write failing screen & dialog widget tests**
Create `test/features/auth/roles_approvals_screen_test.dart` testing `StaffSwitchDialog` PIN entry, `ManagerOverrideDialog` approval, and staff management screen.

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/features/auth/roles_approvals_screen_test.dart`
Expected: Compilation failure.

- [ ] **Step 3: Implement widgets, dialogs, screens & integrate interceptors**
Implement `ActiveStaffBadge`, `StaffSwitchDialog`, `ManagerOverrideDialog`, `StaffManagementScreen`, `PolicySettingsScreen`, and `ApprovalAuditScreen`. Wire routes in `app_router.dart` and integrate approval checks into POS, Returns, and Shifts.

- [ ] **Step 4: Run test to verify it passes**
Run: `flutter test test/features/auth/roles_approvals_screen_test.dart`
Expected: All tests pass.

- [ ] **Step 5: Commit**
```bash
git add lib/features/auth/presentation/ lib/app/app_router.dart lib/features/sales/ lib/features/returns/ lib/features/shifts/ test/features/auth/roles_approvals_screen_test.dart
git commit -m "feat: implement staff switching, manager override dialog and screens"
```

---

### Task 6: Comprehensive Verification & Git Commit

**Files:**
- Whole project verification

- [ ] **Step 1: Run static analysis**
Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 2: Run full test suite**
Run: `flutter test`
Expected: All tests pass (100% success rate).

- [ ] **Step 3: Update documentation & task artifacts**
Update `walkthrough.md` and `task.md`.

- [ ] **Step 4: Final commit**
```bash
git commit -m "feat: complete Phase 8 - Roles, Staff Permissions and Approval Engine"
```

---

## V4.3 Required Tasks: Enforcement Beyond UI

- Replace single nullable user branch with EmployeeBranchMembership; add employee policy overrides and versioned per-action caps.
- Implement adaptive KDF and persistent retry/lockout with protected device secret.
- Enforce permissions in every posting use-case, including collection, supplier payment, expense, stock adjustment and correction, not only the listed screens.
- Add approval payload hash, policy version, expiry, atomic one-time consumption and remote request/decision lifecycle.
- Verify wrong branch, Viewer direct repository call, changed basket, stale/reused approval, employee disable and Owner integrity constraints.
