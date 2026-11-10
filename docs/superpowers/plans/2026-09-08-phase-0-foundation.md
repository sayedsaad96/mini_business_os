# Phase 0 Foundation Implementation Plan

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Establish Phase 0 Foundation for Mini Business OS: precision money/quantity engines, Drift SQLite local database, dependency injection, and Arabic RTL adaptive app shell.

**Architecture:** Layered Feature-First Clean Architecture (`lib/core` and `lib/app`). Core handles non-floating point financial/quantity math, local SQLite database through Drift with platform-aware native connections, service locator via GetIt, and declarative routing via GoRouter.

**Tech Stack:** Flutter 3.47 (Dart 3.13), Drift 2.24, SQLite (`sqlite3_flutter_libs`), flutter_bloc, get_it, go_router, intl, uuid, equatable.

**Spec:** `docs/superpowers/specs/2026-09-08-phase-0-foundation-design.md`

## Global Constraints
- Floating point `double` is strictly prohibited for money and inventory quantities.
- Money stored as integer minor units (`int minorUnits`).
- Quantity stored as deterministic decimal scale (`int rawValue`, `int scale`).
- Arabic RTL first, English LTR ready.
- All code and tests must pass static analysis (`flutter analyze` / `dart analyze`).

---

### Task 1: Package Dependencies Setup

**Files:**
- Modify: `pubspec.yaml`
- Test: Run `flutter pub get`

**Interfaces:**
- Produces: Installed dependencies (`drift`, `sqlite3_flutter_libs`, `flutter_bloc`, `go_router`, `get_it`, `intl`, `uuid`, `equatable`, `drift_dev`, `build_runner`).

- [ ] **Step 1: Update `pubspec.yaml` with core dependencies**
- [ ] **Step 2: Run `flutter pub get`**
- [ ] **Step 3: Verify resolution and commit**

---

### Task 2: Precision Money Engine (TDD)

**Files:**
- Create: `lib/core/money/money.dart`
- Create: `lib/core/money/currency.dart`
- Test: `test/core/money/money_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class Money extends Equatable {
    final int minorUnits;
    final String currencyCode;
    const Money(this.minorUnits, {this.currencyCode = 'EGP'});
    factory Money.fromDecimalString(String amount, {String currencyCode = 'EGP'});
    Money operator +(Money other);
    Money operator -(Money other);
    Money multiply(int factor);
    Money applyDiscountBasisPoints(int basisPoints);
    String formatArabic();
    String formatEnglish();
  }
  ```

- [ ] **Step 1: Write failing tests for Money operations and formatting in `test/core/money/money_test.dart`**
- [ ] **Step 2: Run test to verify failure**
- [ ] **Step 3: Implement `Currency` and `Money` in `lib/core/money/`**
- [ ] **Step 4: Run test to verify it passes**
- [ ] **Step 5: Commit**

---

### Task 3: Precision Quantity Engine (TDD)

**Files:**
- Create: `lib/core/quantity/quantity.dart`
- Create: `lib/core/quantity/unit_scale.dart`
- Test: `test/core/quantity/quantity_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class Quantity extends Equatable {
    final int rawValue;
    final int scale;
    const Quantity(this.rawValue, {this.scale = 1});
    factory Quantity.fromDecimalString(String value, {int scale = 1000});
    Quantity operator +(Quantity other);
    Quantity operator -(Quantity other);
    Quantity convertToScale(int targetScale);
    String toDecimalString();
    String formatArabic({String unitName = ''});
  }
  ```

- [ ] **Step 1: Write failing tests for Quantity conversions and arithmetic in `test/core/quantity/quantity_test.dart`**
- [ ] **Step 2: Run test to verify failure**
- [ ] **Step 3: Implement `Quantity` and `UnitScale` in `lib/core/quantity/`**
- [ ] **Step 4: Run test to verify it passes**
- [ ] **Step 5: Commit**

---

### Task 4: Drift Database Schema & Native Connection

**Files:**
- Create: `lib/core/database/connection/connection.dart`
- Create: `lib/core/database/connection/native.dart`
- Create: `lib/core/database/connection/unsupported.dart`
- Create: `lib/core/database/tables/merchants_table.dart`
- Create: `lib/core/database/tables/branches_table.dart`
- Create: `lib/core/database/tables/devices_table.dart`
- Create: `lib/core/database/tables/users_table.dart`
- Create: `lib/core/database/tables/audit_logs_table.dart`
- Create: `lib/core/database/app_database.dart`
- Test: Run `dart run build_runner build --delete-conflicting-outputs`

**Interfaces:**
- Consumes: `drift`, `sqlite3_flutter_libs`, `path_provider`
- Produces: `AppDatabase` class generated via Drift with tenant tables.

- [ ] **Step 1: Write connection logic supporting Windows AppData and Mobile storage**
- [ ] **Step 2: Define Drift tables (`merchants`, `branches`, `devices`, `users`, `audit_logs`)**
- [ ] **Step 3: Define `AppDatabase` class**
- [ ] **Step 4: Run `dart run build_runner build --delete-conflicting-outputs`**
- [ ] **Step 5: Commit**

---

### Task 5: Database CRUD & Integrity Integration Tests

**Files:**
- Create: `test/core/database/database_test.dart`

**Interfaces:**
- Consumes: `AppDatabase` with in-memory SQLite executor.

- [ ] **Step 1: Write integration tests for merchant, branch, device, user creation and querying**
- [ ] **Step 2: Run `flutter test test/core/database/database_test.dart`**
- [ ] **Step 3: Verify PASS and commit**

---

### Task 6: Dependency Injection, RTL Theme & Adaptive App Shell

**Files:**
- Create: `lib/core/di/injection.dart`
- Create: `lib/app/app_theme.dart`
- Create: `lib/app/app_router.dart`
- Create: `lib/app/app.dart`
- Modify: `lib/main.dart`
- Test: `test/widget_test.dart`

**Interfaces:**
- Produces: Running Flutter app with Arabic RTL directionality, Material 3 slate/emerald theme, initialized DI, and GoRouter shell.

- [ ] **Step 1: Configure GetIt service locator in `lib/core/di/injection.dart`**
- [ ] **Step 2: Build `AppTheme` with merchant-focused typography and palette**
- [ ] **Step 3: Configure `AppRouter` with splash/activation/home routes**
- [ ] **Step 4: Update `lib/app/app.dart` and `lib/main.dart`**
- [ ] **Step 5: Update widget test and run `flutter test`**
- [ ] **Step 6: Run `flutter analyze` to guarantee 0 errors/warnings**
- [ ] **Step 7: Commit**
