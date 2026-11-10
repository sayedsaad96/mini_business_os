# Mini Business OS — Phase 0: Foundation Design Spec

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview
Phase 0 establishes the architectural, structural, and numerical foundation of **Mini Business OS**. It sets up the local-first storage engine (Drift + SQLite), deterministic fixed-scale money and quantity math engines, dependency injection, routing, theme, and Arabic RTL configuration.

## 2. Platform & Toolchain Scope
- **Framework:** Flutter 3.47.0 (Dart 3.13.0)
- **Target OS:** Windows Desktop, Android, iOS (Owner), Web (Admin baseline)
- **Architecture Pattern:** Clean Feature-First Architecture with Cubit/BLoC state management
- **Local Persistence:** Drift 2.x + SQLite (using `sqlite3_flutter_libs`)

## 3. Package Dependencies (`pubspec.yaml`)
### Runtime Dependencies
- `drift: ^2.24.0` — Type-safe, reactive SQLite persistence.
- `sqlite3_flutter_libs: ^0.5.24` — Bundled native SQLite binaries for Windows, Android, iOS.
- `path_provider: ^2.1.2` & `path: ^1.9.0` — File paths for local SQLite storage.
- `flutter_bloc: ^8.1.6` — State management.
- `go_router: ^14.2.0` — Declarative routing.
- `get_it: ^7.7.0` — Dependency injection / Service locator.
- `intl: ^0.19.0` — Localization & date/number formatting.
- `uuid: ^4.4.0` — Local UUID generation for entities and outbox events.
- `equatable: ^2.0.5` — Value equality for domain objects and states.

### Dev Dependencies
- `drift_dev: ^2.24.0` — Drift code generator.
- `build_runner: ^2.4.9` — Code generation pipeline.
- `test: ^1.25.0` & `flutter_test` — Comprehensive unit testing.

## 4. Core Modules & Engine Design

### 4.1 Precision Money Engine (`lib/core/money/`)
- **No Floating Point:** Floating point numbers (`double`) are prohibited for financial values.
- **Representation:** Integer minor units (`int minorUnits`, e.g. 100.50 EGP = 10050 minor units with default scale of 2 decimals / 100).
- **Domain Object `Money`:**
  - `Money.fromMinorUnits(int minorUnits, {String currency = 'EGP'})`
  - `Money.fromDecimalString(String amount, {String currency = 'EGP'})` (safely converted via integer math)
  - Operations: `+`, `-`, `* (int/quantity)`, `applyDiscountBasisPoints(int basisPoints)`
  - Formatting: `formatArabic()` -> `١٠٠٫٥٠ ج.م`, `formatEnglish()` -> `100.50 EGP`.

### 4.2 Precision Quantity Engine (`lib/core/quantity/`)
- **Deterministic Decimal/Scale Representation:** For fractional items (meters, kilograms, liters).
- **Domain Object `Quantity`:**
  - `int rawValue` & `int scale` (e.g. 49.525 meters -> `rawValue: 49525, scale: 1000`).
  - Unit scaling & conversion support (e.g. 1 carton = 100 spools).
  - Arithmetic operations maintaining scale precision and preventing precision loss.

### 4.3 Database Layer (`lib/core/database/`)
- **Connection:**
  - Windows: Resolves DB path in `%APPDATA%\mini_business_os\mini_business_os.sqlite`.
  - Android/iOS: Resolves DB path in Application Documents directory.
- **Initial Tables (Foundation & Tenant Schema):**
  - `merchants`: `id` (Text PK), `merchant_code`, `business_name`, `business_preset`, `currency`, `created_at`, `sync_status`.
  - `branches`: `id` (Text PK), `merchant_id` (FK), `branch_code`, `name`, `status`, `created_at`.
  - `devices`: `id` (Text PK), `merchant_id`, `branch_id`, `device_name`, `platform`, `is_active`, `activated_at`.
  - `users`: `id` (Text PK), `merchant_id`, `name`, `role`, `pin_hash`, `is_active`, `created_at`.
  - `audit_logs`: `id` (Text PK), `merchant_id`, `branch_id`, `user_id`, `action`, `entity_type`, `entity_id`, `details_json`, `created_at`.

### 4.4 Application Shell & Adaptive Theming
- **RTL & Arabic-First:** Directionality RTL, Cairo font fallback with clean modern Material 3 styling.
- **Theme Palette:**
  - Primary: Merchant Slate/Indigo (`#1E293B` / `#0284C7`)
  - Accent/Action: Emerald (`#10B981`)
  - Warning/Decision: Amber (`#F59E0B`)
  - Error: Rose (`#EF4444`)
- **Adaptive Layout:** Prepared for Windows Desktop (Keyboard/mouse cashier) and Mobile (Touch-first).
- **Router:** GoRouter routing with splash, activation guard, and home landing.

## 5. Verification Plan
- Unit tests for `Money` (addition, subtraction, discount calculation, formatting, division edge-cases).
- Unit tests for `Quantity` (multi-scale conversions, integer scaling, fractional operations).
- Integration test for Drift DB (table creation, basic CRUD for Merchants, Branches, Devices).
- Flutter build verification on Windows.
