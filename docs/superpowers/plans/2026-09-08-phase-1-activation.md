# Phase 1 Activation Implementation Plan

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement Phase 1 Merchant, Branch, and Device Activation subsystem, with token redemption, Business Presets configuration, Drift atomic database storage, ActivationCubit, and Arabic RTL activation UI shell.

**Architecture:** Domain-driven feature slice in `lib/features/activation/`. Clean separation into domain models (`BusinessPreset`, `ActivationPayload`), `ActivationRepository` interface, data implementation using Drift `db.transaction(...)`, `ActivationCubit` for state handling, and interactive activation UI with GoRouter guard.

**Tech Stack:** Flutter 3.47, Drift 2.x, flutter_bloc, get_it, go_router, uuid, equatable.

**Spec:** `docs/superpowers/specs/2026-09-08-phase-1-activation-design.md`

## Global Constraints
- Clean feature-first architecture (`lib/features/activation/`).
- Atomic transactions for multi-table local persistence (Merchant + Branch + Device + Initial User + AuditLog).
- Arabic RTL first with merchant-friendly terminology.
- All tests and static analysis (`flutter analyze`) must pass with 0 errors/warnings.

---

### Task 1: Domain Models & Business Presets

**Files:**
- Create: `lib/features/activation/domain/models/business_preset.dart`
- Create: `lib/features/activation/domain/models/activation_payload.dart`
- Create: `lib/features/activation/domain/repositories/activation_repository.dart`
- Test: `test/features/activation/activation_payload_test.dart`

**Interfaces:**
- Produces: `BusinessPreset`, `ActivationPayload`, and `ActivationRepository` interface.

- [ ] **Step 1: Write failing test in `test/features/activation/activation_payload_test.dart`**
- [ ] **Step 2: Implement `BusinessPreset`, `ActivationPayload`, and `ActivationRepository`**
- [ ] **Step 3: Run test to verify pass**
- [ ] **Step 4: Commit**

---

### Task 2: Activation Data Implementation with Drift Transactions

**Files:**
- Create: `lib/features/activation/data/repositories/activation_repository_impl.dart`
- Test: `test/features/activation/activation_repository_test.dart`

**Interfaces:**
- Consumes: `AppDatabase`, `ActivationRepository`, `ActivationPayload`, `BusinessPreset`.
- Produces: `ActivationRepositoryImpl` executing atomic transactions and audit logging.

- [ ] **Step 1: Write failing integration test in `test/features/activation/activation_repository_test.dart`**
- [ ] **Step 2: Implement `ActivationRepositoryImpl`**
- [ ] **Step 3: Run test to verify pass**
- [ ] **Step 4: Commit**

---

### Task 3: ActivationCubit State Management

**Files:**
- Create: `lib/features/activation/presentation/cubit/activation_state.dart`
- Create: `lib/features/activation/presentation/cubit/activation_cubit.dart`
- Test: `test/features/activation/activation_cubit_test.dart`

**Interfaces:**
- Consumes: `ActivationRepository`.
- Produces: `ActivationCubit` emitting `ActivationInitial`, `ActivationLoading`, `ActivationSuccess`, `ActivationFailure`.

- [ ] **Step 1: Write unit test in `test/features/activation/activation_cubit_test.dart`**
- [ ] **Step 2: Implement `ActivationState` and `ActivationCubit`**
- [ ] **Step 3: Run test to verify pass**
- [ ] **Step 4: Commit**

---

### Task 4: Activation Screen & Router Guard Integration

**Files:**
- Create: `lib/features/activation/presentation/screens/activation_screen.dart`
- Modify: `lib/app/app_router.dart`
- Modify: `lib/core/di/injection.dart`
- Test: `test/features/activation/activation_screen_test.dart`

**Interfaces:**
- Connects `ActivationCubit` to UI, adds preset selection cards, code input with demo helper chips, and hooks router redirect guard.

- [ ] **Step 1: Register `ActivationRepository` and `ActivationCubit` in DI (`lib/core/di/injection.dart`)**
- [ ] **Step 2: Build `ActivationScreen` in `lib/features/activation/presentation/screens/activation_screen.dart`**
- [ ] **Step 3: Connect router redirect guard in `lib/app/app_router.dart`**
- [ ] **Step 4: Write and run widget tests in `test/features/activation/activation_screen_test.dart`**
- [ ] **Step 5: Run full test suite and `flutter analyze`**
- [ ] **Step 6: Commit**
