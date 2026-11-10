# Phase 2 Implementation Plan: Products, Units & Multi-Unit Inventory Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

This plan guides the implementation of Phase 2 using Test-Driven Development (TDD), zero floating-point math, clean layered architecture, and Arabic-first UI.

---

## Proposed Tasks

### Task 1: Drift Schema & Database Tables for Products & Inventory
- Create tables:
  - `lib/core/database/tables/categories_table.dart` (`Categories`)
  - `lib/core/database/tables/units_table.dart` (`Units`)
  - `lib/core/database/tables/products_table.dart` (`Products`)
  - `lib/core/database/tables/product_units_table.dart` (`ProductUnits`)
  - `lib/core/database/tables/stock_levels_table.dart` (`StockLevels`)
  - `lib/core/database/tables/stock_movements_table.dart` (`StockMovements`)
- Register new tables in `lib/core/database/app_database.dart` and update schemaVersion.
- Run `dart run build_runner build --delete-conflicting-outputs`.
- Write Drift integration tests in `test/core/database/products_inventory_tables_test.dart` verifying CRUD, foreign keys, and indexes.

### Task 2: Domain Layer & Unit Presets (TDD)
- Domain entities in `lib/features/products/domain/models/`:
  - `unit.dart` (Unit entity)
  - `category.dart` (Category entity)
  - `product.dart` (Product entity with packaging units, Money price and cost)
  - `product_packaging_unit.dart`
- Domain entities in `lib/features/inventory/domain/models/`:
  - `stock_level.dart`
  - `stock_movement.dart` (with `StockMovementType`)
- Beachhead Presets Seeder in `lib/features/products/domain/services/preset_catalog_seeder.dart`:
  - Garment supplies preset units: قطعة (scale 1), متر (scale 1000), بكرة (scale 1), كونة (scale 1), علبة (scale 1), دستة (scale 1), كرتونة (scale 1), ثوب (scale 1000), باكو (scale 1).
  - Garment supplies categories: خيوط، أزرار، سحابات، أقمشة، كلف ودانتيل، مستلزمات خياطة.
- Unit tests in `test/features/products/product_domain_test.dart` and `test/features/inventory/inventory_domain_test.dart`.

### Task 3: Data Layer & Atomic Repositories (TDD)
- `lib/features/products/data/repositories/product_repository_impl.dart`:
  - Fetch categories, units, and products.
  - Search by query (Arabic substring) or barcode.
  - `saveProduct(...)` inside an atomic transaction; automatically registers opening stock if provided.
- `lib/features/inventory/data/repositories/inventory_repository_impl.dart`:
  - `getStockLevels(branchId)`
  - `adjustStock(...)`: computes difference, logs `StockMovement`, updates `StockLevels`, records `AuditLog`.
  - `recordDamage(...)`: decrements stock, records `StockMovement`, records `AuditLog`.
  - Moving Weighted Average (MWA) calculation.
- Integration tests in `test/features/products/product_repository_test.dart` and `test/features/inventory/inventory_repository_test.dart`.

### Task 4: State Management (Cubit) & DI
- `lib/features/products/presentation/cubit/products_cubit.dart` & `products_state.dart`.
- `lib/features/inventory/presentation/cubit/inventory_cubit.dart` & `inventory_state.dart`.
- Register in `lib/core/di/injection.dart`.
- Unit tests in `test/features/products/products_cubit_test.dart` and `test/features/inventory/inventory_cubit_test.dart`.

### Task 5: UI Screens & Workflows (Arabic RTL, Desktop + Mobile)
- `lib/features/products/presentation/screens/products_list_screen.dart`:
  - Header with search input & barcode trigger.
  - Category selector pills.
  - Product list/grid with price, stock badge, and unit tags.
- `lib/features/products/presentation/screens/product_form_screen.dart`:
  - Name, category, base unit, packaging units (e.g. 1 علبة = 12 قطعة), selling price, cost price, opening quantity.
- `lib/features/inventory/presentation/screens/inventory_screen.dart`:
  - Stock summary cards (total value, low stock items).
  - Stock level table/cards.
  - Movement ledger tab (`StockMovements`).
  - Quick stock adjustment / damage dialog.
- Connect routes in `lib/app/app_router.dart`.
- Widget and flow tests in `test/features/products/products_screen_test.dart` and `test/features/inventory/inventory_screen_test.dart`.

### Task 6: Final Verification & Commit
- Run `flutter test` across the full test suite.
- Run `flutter analyze`.
- Commit changes and document completion.
