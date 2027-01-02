# Wave 1 — Smart POS & Sales Growth Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver Wave 1 of the value-added roadmap (parked carts, price tiers + customer price memory + floor-price approval guard, read-only supplier price comparison, and missed-demand restock alerts with WhatsApp share flow) on top of the existing `commercial_records` store with zero database schema migration (`schemaVersion` stays `39`).

**Architecture:** All new branch-scoped metadata (`parked_carts`, `price_tiers`, `customer_price_tiers`) is stored in the existing `CommercialRecords` table via `CommercialScope`, so backup/restore picks it up automatically with zero Drift migration. Financial, stock, and approval boundaries remain owned by `PostingGateway`, `Products.minSellingPrice`, `ApprovalActionType.belowMinPrice`, and `MissedDemandService`; read-only advisory logic never writes to ledgers or blocks posting if a helper fails.

**Tech Stack:** Flutter / Dart (`sdk: ^3.13.0`), Drift / SQLite (`schemaVersion = 39`), `flutter_bloc`, `get_it`, `equatable`, `uuid`, `share_plus` (already installed — no new packages required).

**Spec:** [docs/superpowers/specs/2027-01-02-value-added-expansion-design.md](../specs/2027-01-02-value-added-expansion-design.md)

## Global Constraints

- **No separate git worktree:** Verify and commit pending Help/Catalog changes on `master` first (with user confirmation), then create a regular git branch `feature/value-added-wave-1` directly from clean `master`.
- **Schema freeze:** Do NOT bump `AppDatabase.schemaVersion` (must stay `39`) and do NOT add new Drift tables or columns in Wave 1.
- **Exact math only:** Use `Money` (integer minor units) and `Quantity` (`rawValue / scale`, `baseUnitMultiplier`); never use `double` for pricing, unit conversion, or comparison.
- **Branch & permission isolation:** All writes check `CommercialScope` / `AppCapability` / `OperatorControlService`; UI hiding is never the sole guard.
- **Non-destructive commercial memory:** Parking carts never creates `sales` or `stock_levels` writes; supplier comparison is strictly read-only; post-commit missed-demand hooks never roll back `receivePurchase` or `completeWorkOrder`.
- **Localization & layout:** Full AR/EN (`context.tr(...)` / `l10n(...)`), RTL/LTR, Windows Desktop & Android Mobile (>= 320dp width).
- **WhatsApp zero-dependency rule:** Build `https://wa.me/...` URI strings and share/copy via existing `share_plus` / `Clipboard`; do NOT add `url_launcher` or WhatsApp Cloud API in Wave 1.

## Review Focus

- **Stale parked cart on resume:** Product was deactivated, deleted, or its price/stock changed while parked → `resumeParked` validates against live catalog, skips/flags inactive items with a clear message, refreshes current product references, and never crashes or allows negative stock (tested in Task 1).
- **Unit mismatch in price tiers:** A tier price configured for a carton (`unitId = carton`) must never apply to single pieces (`unitId = piece`) or vice versa (tested in Task 2).
- **Floor-price enforcement:** Selecting a price tier or manual override below `Products.minSellingPrice` triggers `ApprovalActionType.belowMinPrice` and cannot silently post without authorization (tested in Task 2).
- **Cross-unit supplier price comparison:** Comparing a purchase line in cartons (e.g., 12 pieces) against a single-piece quote normalizes strictly via `baseUnitMultiplier` and `Quantity` scale with integer math, and excludes cancelled purchases (tested in Task 3).
- **Consent & idempotency on missed-demand notifications:** Records with `contact_consent == false` or empty phone never appear in `listReadyToNotify()` or produce WhatsApp URIs; already-notified or closed records do not notify twice; hook failures never abort `completeWorkOrder` or `receivePurchase` (tested in Task 4).

---

### Task 0: Clean `master` Baseline & Regular Git Branch (NO Worktree)

**Files:**
- Read/verify only (no feature edits in this task).

**Interfaces:**
- Consumes: Current workspace on `master` (contains uncommitted Help/Catalog changes: modified `lib/app/app_router.dart`, `lib/app/screens/merchant_home_screen.dart`, `lib/app/widgets/home_operations_directory.dart`, `lib/core/design/app_icons.dart`, `lib/features/owner/presentation/widgets/owner_shell_screen.dart`, `macos/Flutter/GeneratedPluginRegistrant.swift`, `pubspec.yaml`, plus untracked `assets/catalog/`, `docs/catalog/`, `docs/portfolio/`, `lib/features/help/`, `test/catalog/`, `test/features/help/`, `tool/catalog/`).
- Produces: Clean `master` + checked-out regular branch `feature/value-added-wave-1`.

- [ ] **Step 1: Inspect git state and confirm we are on `master`**

Run: `git status -sb; git branch --show-current`
Expected: `master` with the Help/Catalog files listed above.

- [ ] **Step 2: Run baseline analysis and tests on `master`**

Run: `flutter analyze --no-pub; flutter test --no-pub --reporter expanded`
Expected: Record exact baseline pass/fail counts before committing or branching. Stop if unexpected failures appear.

- [ ] **Step 3: Confirm with user and commit pending Help/Catalog changes onto `master`**

*(Only after explicit user confirmation of the commit message and included files.)*
```powershell
git add -A
git commit -m "feat(help): add visual catalog and in-app user guide"
git status -sb
```
Expected: `## master...origin/master` (ahead 1) with clean working tree.

- [ ] **Step 4: Create and switch to a regular branch from clean `master` (NO `git worktree`)**

```powershell
git checkout -b feature/value-added-wave-1
git branch --show-current
```
Expected: `feature/value-added-wave-1` checked out directly in `d:\Flutter\mini_business_os`.

---

### Task 1: Commercial Record Kinds & Parked Carts (`parked_carts`)

**Files:**
- Modify: `lib/core/database/tables/commercial_records_table.dart` (add `'parked_carts'`, `'price_tiers'`, `'customer_price_tiers'` to `commercialRecordKinds`)
- Create: `lib/features/sales/domain/services/parked_cart_service.dart`
- Modify: `lib/features/sales/presentation/cubit/pos_state.dart`
- Modify: `lib/features/sales/presentation/cubit/pos_cubit.dart`
- Modify: `lib/features/sales/presentation/widgets/pos_toolbar.dart`
- Modify: `lib/features/sales/presentation/screens/pos_screen.dart`
- Create: `lib/features/sales/presentation/dialogs/parked_carts_sheet.dart`
- Test: `test/features/sales/parked_cart_service_test.dart`

**Interfaces:**
- Consumes: `CommercialScope` (`lib/features/commercial/domain/feature_access.dart`), `Cart` / `CartItem` (`lib/features/sales/domain/models/cart.dart`), `ProductRepository`, `PosCubit`, `PosState`.
- Produces:
  - `ParkedCartSummary` (`id`, `label`, `customerId`, `customerName`, `itemCount`, `totalMinor`, `currencyCode`, `parkedAt`, `actorId`).
  - `ResumedCartResult` (`Cart cart`, `List<String> skippedProductNames`, `List<String> warnings`).
  - `ParkedCartService(CommercialScope scope)`:
    - `Future<String> parkCart({required Cart cart, String? label, String? requestId})`
    - `Future<List<ParkedCartSummary>> listParked()`
    - `Future<ResumedCartResult> resumeParked(String id, {required ProductRepository productRepository, required String merchantId, required String branchId, bool removeAfterResume = true})`
    - `Future<void> deleteParked(String id)`
  - `PosState` additions: `int parkedCartsCount`, `List<String> resumeWarnings`.
  - `PosCubit` additions: `parkCurrentCart({String? label})`, `refreshParkedCartsCount()`, `resumeParkedCart(String id)`, `deleteParkedCart(String id)`.

- [ ] **Step 1: Write failing tests in `test/features/sales/parked_cart_service_test.dart`**

Cover exact assertions:
- `park_and_list_does_not_touch_sales_or_stock`: Park a 2-item cart → `listParked()` returns 1 summary with exact `itemCount == 2` and `totalMinor == cart.total.minorUnits`; SQL counts on `sales` and `stock_levels` remain unchanged.
- `park_rejects_empty_cart`: Calling `parkCart` with empty `Cart` throws `ArgumentError`.
- `resume_validates_live_catalog_and_skips_inactive_product`: Deactivate one product after parking → `resumeParked()` restores only the active product with fresh `Product` data, puts the deactivated product name in `skippedProductNames`, and never throws.
- `resume_refreshes_changed_price_with_warning`: Change product `defaultSellingPrice` after parking → `resumeParked()` emits a warning entry noting the price difference while preserving quantity/unit.
- `idempotent_park_request_id`: Calling `parkCart` twice with the same `requestId` keeps 1 row in `commercial_records`.
- `delete_parked_removes_record`: Deleting removes it from `listParked()`.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test --no-pub test/features/sales/parked_cart_service_test.dart`
Expected: FAIL (missing `parked_cart_service.dart` / `'parked_carts'` not in `commercialRecordKinds`).

- [ ] **Step 3: Add `'parked_carts'`, `'price_tiers'`, `'customer_price_tiers'` to `commercialRecordKinds` in `lib/core/database/tables/commercial_records_table.dart`**

Keep all existing entries verbatim.

- [ ] **Step 4: Implement `ParkedCartService` in `lib/features/sales/domain/services/parked_cart_service.dart`**

Serialize `Cart` fields using exact integer `minorUnits`, `quantity.rawValue`, `quantity.scale`, `baseUnitMultiplier`, `unitId`, `productId`, and `invoiceDiscount.minorUnits`. Gate mutations/reads with `AppCapability.createSale`. Use `scope.put` / `scope.read` / `scope.rows` inside `scope.db.transaction`; for `deleteParked`, mark a `deleted: true` tombstone or delete the row scoped to `(merchantId, branchId, 'parked_carts', id)` so no cross-branch delete can occur.

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test --no-pub test/features/sales/parked_cart_service_test.dart`
Expected: PASS (all 6 tests green).

- [ ] **Step 6: Wire `PosState`, `PosCubit`, `PosToolbar`, `parked_carts_sheet.dart`, and `pos_screen.dart`**

Add compact «تعليق» / «المعلّقة (N)» controls in `PosToolbar` (desktop and mobile widths >= 320dp) opening `ParkedCartsSheet`. On resume, show any `warnings` / `skippedProductNames` via `AppSnackBar` without blocking editing or checkout. Keep `PosCubit` constructor parameters optional (`ParkedCartService? parkedCartService`) so all existing callers and tests stay untouched.

- [ ] **Step 7: Run POS regression tests**

Run: `flutter test --no-pub test/features/sales/pos_cubit_test.dart test/features/sales/pos_screen_test.dart test/features/sales/parked_cart_service_test.dart`
Expected: PASS.

- [ ] **Step 8: Commit Task 1**

```powershell
git add lib/core/database/tables/commercial_records_table.dart lib/features/sales/domain/services/parked_cart_service.dart lib/features/sales/presentation/dialogs/parked_carts_sheet.dart lib/features/sales/presentation/cubit/pos_state.dart lib/features/sales/presentation/cubit/pos_cubit.dart lib/features/sales/presentation/widgets/pos_toolbar.dart lib/features/sales/presentation/screens/pos_screen.dart test/features/sales/parked_cart_service_test.dart
git commit -m "feat(sales): add branch-scoped parked carts to POS"
```

---

### Task 2: Price Tiers, Customer Price Memory & Floor-Price Approval Hook

**Files:**
- Create: `lib/features/products/domain/services/price_tier_service.dart`
- Create: `lib/features/products/presentation/screens/price_tiers_screen.dart`
- Modify: `lib/features/parties/presentation/screens/party_detail_screen.dart`
- Modify: `lib/features/sales/presentation/cubit/pos_state.dart`
- Modify: `lib/features/sales/presentation/cubit/pos_cubit.dart`
- Modify: `lib/features/sales/presentation/screens/pos_screen.dart`
- Test: `test/features/products/price_tier_service_test.dart`
- Test: `test/features/sales/pos_price_tier_test.dart`

**Interfaces:**
- Consumes: `CommercialScope`, `Products.minSellingPrice`, `PosState.lastCustomerPrices`, `SaleRepository.getLastCustomerUnitPrice`, `ApprovalActionType.belowMinPrice` (`lib/features/auth/domain/models/approval_action.dart`).
- Produces:
  - `PriceTier` (`id`, `name`, `isDefault`, `unitPricesMinor` keyed by `'$productId:$unitId'`).
  - `ResolvedCustomerPrice` (`Money price`, `String source` — `'tier'` | `'last_sale'` | `'default'`, `String? tierName`, `bool isBelowMinSellingPrice`).
  - `PriceTierService(CommercialScope scope)`:
    - `Future<String> saveTier({String? id, required String name, Map<String, int> unitPricesMinor = const {}, int? discountPercent})`
    - `Future<List<PriceTier>> listTiers()`
    - `Future<void> assignCustomerTier({required String customerId, String? tierId})`
    - `Future<String?> getCustomerTierId(String customerId)`
    - `Future<ResolvedCustomerPrice?> resolveUnitPrice({required String customerId, required String productId, required String unitId, required Money defaultPrice, required Money? minSellingPrice, CustomerLastPrice? lastCustomerPrice})`
  - `PosState` additions: `String? activePriceTierName`, `Map<String, ResolvedCustomerPrice> resolvedTierPrices`.

- [ ] **Step 1: Write failing tests in `test/features/products/price_tier_service_test.dart` and `test/features/sales/pos_price_tier_test.dart`**

Cover exact assertions:
- `unit_id_exact_match_only`: Tier price for `(productA, cartonUnit)` returns `null` / falls back to default when resolving `(productA, pieceUnit)` (never mixes carton and piece).
- `assign_and_clear_customer_tier`: Assign wholesale tier to customer → resolves tier price; clear (`tierId: null`) → falls back to `last_sale` or `default`.
- `flags_below_min_selling_price`: When tier price or discount result is strictly less than `product.minSellingPrice`, `isBelowMinSellingPrice == true`.
- `pos_applies_tier_and_keeps_last_price_badge`: Selecting a tiered customer in `PosCubit` updates `activePriceTierName` and resolves cart item prices cleanly while keeping `lastCustomerPrices` populated as a hint badge (existing `pos_commercial_memory_and_documents_test.dart` stays green).
- `pos_below_min_price_requires_approval`: Trying to check out an item whose unit price is below `minSellingPrice` routes through existing `CheckoutApprovalPrompt` / `ApprovalActionType.belowMinPrice` and refuses silent completion when denied.

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test --no-pub test/features/products/price_tier_service_test.dart test/features/sales/pos_price_tier_test.dart`
Expected: FAIL (missing `price_tier_service.dart`).

- [ ] **Step 3: Implement `PriceTierService` in `lib/features/products/domain/services/price_tier_service.dart`**

Store tier definitions under kind `'price_tiers'` and customer mappings under `'customer_price_tiers'` (keyed by `customerId`). Gate mutations with `AppCapability.manageProducts` / `AppCapability.manageParties` and reads with `AppCapability.viewProducts` / `AppCapability.createSale`. Use integer math exclusively when computing optional tier `discountPercent` (`(BigInt.from(defaultPrice.minorUnits) * BigInt.from(100 - discountPercent) + BigInt.from(50)) ~/ BigInt.from(100)`).

- [ ] **Step 4: Build `PriceTiersScreen` and add customer tier picker to `party_detail_screen.dart`**

Show concise Arabic/English labels (قطاعي / نص جملة / جملة / خاص). Do not block creating/editing customers when `PriceTierService` is unconfigured or gated off.

- [ ] **Step 5: Wire optional `PriceTierService?` into `PosCubit`, `PosState`, and `PosScreen`**

When a customer is selected, resolve tier name + unit prices for cart lines; show a concise chip «شريحة: جملة» or «آخر سعر للعميل: …» and highlight any line below `minSellingPrice`. Verify checkout calls the existing `ApprovalActionType.belowMinPrice` path when any line is below floor price.

- [ ] **Step 6: Run product, sales, and approval tests**

Run: `flutter test --no-pub test/features/products/price_tier_service_test.dart test/features/sales/pos_price_tier_test.dart test/features/sales/pos_commercial_memory_and_documents_test.dart test/features/sales/pos_cubit_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit Task 2**

```powershell
git add lib/features/products/domain/services/price_tier_service.dart lib/features/products/presentation/screens/price_tiers_screen.dart lib/features/parties/presentation/screens/party_detail_screen.dart lib/features/sales/presentation/cubit/pos_state.dart lib/features/sales/presentation/cubit/pos_cubit.dart lib/features/sales/presentation/screens/pos_screen.dart test/features/products/price_tier_service_test.dart test/features/sales/pos_price_tier_test.dart
git commit -m "feat(pricing): add price tiers, customer memory badges, and floor-price guard"
```

---

### Task 3: Automatic Supplier Price Comparison (Read-Only Advisory)

**Files:**
- Create: `lib/features/purchases/domain/services/supplier_price_comparison_service.dart`
- Modify: `lib/features/purchases/presentation/cubit/purchase_form_state.dart`
- Modify: `lib/features/purchases/presentation/cubit/purchase_form_cubit.dart`
- Modify: `lib/features/purchases/presentation/screens/purchase_form_screen.dart`
- Modify: `lib/features/purchases/presentation/screens/purchase_planner_screen.dart`
- Test: `test/features/purchases/supplier_price_comparison_test.dart`

**Interfaces:**
- Consumes: `AppDatabase` tables `purchases`, `purchase_items`, `suppliers`, and optional `commercial_records` (`kind = 'supplier_quotes'`).
- Produces:
  - `SupplierPriceQuote` (`supplierId`, `supplierName`, `baseUnitCostAccounting` in `1/10000` integer precision, `displayUnitCost` in `Money` for the requested unit, `unitName`, `recordedAt`, `source` — `'purchase'` | `'quote'`).
  - `SupplierPriceComparison` (`productId`, `unitId`, `SupplierPriceQuote? cheapest`, `SupplierPriceQuote? lastFromSelectedSupplier`, `List<SupplierPriceQuote> allQuotes`).
  - `SupplierPriceComparisonService(AppDatabase db)`:
    - `Future<SupplierPriceComparison> compareForProduct({required String merchantId, required String branchId, required String productId, required String unitId, required int baseUnitMultiplier, required int quantityScale, String? selectedSupplierId, int lookbackDays = 90})`

- [ ] **Step 1: Write failing tests in `test/features/purchases/supplier_price_comparison_test.dart`**

Cover exact assertions:
- `normalizes_carton_vs_piece_with_exact_integer_math`: Supplier A sold 1 carton (12 pieces) for `9600` minor units (`8.00` EGP/piece); Supplier B sold 1 piece for `850` minor units (`8.50` EGP/piece) → `cheapest.supplierId == supplierA` and exact unit cost equals `800` minor units with zero float rounding drift.
- `excludes_cancelled_purchases_and_out_of_window_rows`: A cheaper purchase marked `status = 'cancelled'` or older than `lookbackDays` is ignored.
- `isolates_branch_and_merchant`: Purchases from another branch or merchant never leak into `cheapest`.
- `includes_selected_supplier_last_price`: Returns both `cheapest` (Supplier A) and `lastFromSelectedSupplier` (Supplier B) when Supplier B is selected.
- `empty_history_returns_null_quotes_gracefully`: New product returns `cheapest == null`, no exception.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test --no-pub test/features/purchases/supplier_price_comparison_test.dart`
Expected: FAIL (missing `supplier_price_comparison_service.dart`).

- [ ] **Step 3: Implement `SupplierPriceComparisonService` in `lib/features/purchases/domain/services/supplier_price_comparison_service.dart`**

Run a parameterized SQL query over `purchase_items JOIN purchases JOIN suppliers` filtering `merchant_id`, `branch_id`, `product_id`, `status != 'cancelled'`, and `created_at >= cutoff`. Normalize each line cost into integer `1/10000` major-unit accounting precision using `BigInt` (`(lineNetMinor * 100 * quantityScale) ~/ (quantityValue * baseUnitMultiplier)`), then convert back to the requested `unitId` using `baseUnitMultiplier`. Optionally merge `supplier_quotes` when a `CommercialScope` is supplied.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test --no-pub test/features/purchases/supplier_price_comparison_test.dart`
Expected: PASS.

- [ ] **Step 5: Display compact comparison hint in `PurchaseFormScreen` and `PurchasePlannerScreen`**

Wire optional `SupplierPriceComparisonService?` into `PurchaseFormCubit` and `PurchaseFormState` (`Map<String, SupplierPriceComparison> priceComparisons`). Show one quiet line per item: «أرخص مورد آخر 90 يوم: X بسعر Y (آخر شراء من الحالي: Z)». Comparison failures are silently ignored so purchasing is never blocked.

- [ ] **Step 6: Run purchase regression tests**

Run: `flutter test --no-pub test/features/purchases/supplier_price_comparison_test.dart test/features/purchases/purchase_form_cubit_test.dart test/features/purchases/purchase_planner_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit Task 3**

```powershell
git add lib/features/purchases/domain/services/supplier_price_comparison_service.dart lib/features/purchases/presentation/cubit/purchase_form_state.dart lib/features/purchases/presentation/cubit/purchase_form_cubit.dart lib/features/purchases/presentation/screens/purchase_form_screen.dart lib/features/purchases/presentation/screens/purchase_planner_screen.dart test/features/purchases/supplier_price_comparison_test.dart
git commit -m "feat(purchases): add read-only supplier price comparison hints"
```

---

### Task 4: Missed Demand Restock Hook (Purchases + Work Orders) & WhatsApp Notification Flow

**Files:**
- Modify: `lib/features/sales/domain/services/missed_demand.dart`
- Modify: `lib/features/purchases/data/repositories/purchase_repository_impl.dart` (non-blocking post-commit hook)
- Modify: `lib/features/manufacturing/data/repositories/work_order_repository_impl.dart` (non-blocking post-commit hook in `completeWorkOrder`)
- Modify: `lib/features/sales/presentation/widgets/missed_demand_screen.dart`
- Modify: `lib/features/purchases/presentation/screens/purchase_detail_screen.dart`
- Test: `test/features/sales/missed_demand_restock_notify_test.dart`

**Interfaces:**
- Consumes: Existing `MissedDemandService` (`markAvailable`, `availableDemandIds`, `phone`, `contact_consent`), `share_plus`, `Clipboard`, `PurchaseRepositoryImpl.receivePurchase`, `WorkOrderRepositoryImpl.completeWorkOrder`.
- Produces on `MissedDemandService`:
  - `ReadyToNotifyDemand` (`demandId`, `productId`, `name`, `phone`, `quantityDisplay`, `availableAt`).
  - `Future<List<ReadyToNotifyDemand>> listReadyToNotify()`
  - `Future<void> markNotified(String demandId, {String channel = 'whatsapp'})`
  - `static Uri buildWhatsAppRestockUri({required String phone, required String businessName, required String productName, required bool isEnglish})`
  - `static String buildWhatsAppRestockMessage({required String businessName, required String productName, required bool isEnglish})`
  - `static Future<void> notifyAvailableSafely({required Iterable<String> productIds})` (checks `CommercialScope.current(ValueFeature.lostSales, AppCapability.createPurchase)`; catches and suppresses any failure so caller commits are never affected).

- [ ] **Step 1: Write failing tests in `test/features/sales/missed_demand_restock_notify_test.dart`**

Cover exact assertions:
- `excludes_records_without_consent_or_phone`: Demands with `contact_consent == false` or empty/null `phone` NEVER appear in `listReadyToNotify()` and `buildWhatsAppRestockUri` throws `ArgumentError` on blank/invalid phone.
- `marks_notified_and_prevents_duplicate_listing`: After `markAvailable([productId])`, the consented demand appears in `listReadyToNotify()`; after `markNotified(demandId)`, it is excluded from subsequent `listReadyToNotify()` calls and `history` contains the `notified` event with `channel: 'whatsapp'`.
- `closed_or_fulfilled_demand_not_notified`: Demands marked `closed` or with zero remaining quantity are excluded.
- `builds_valid_wa_me_uri_ar_and_en`: Normalizes digits (strips spaces/dashes/leading `00`/`+`), encodes Arabic & English message text properly into `https://wa.me/<digits>?text=...`.
- `notify_available_safely_swallows_errors_without_throwing`: Calling `notifyAvailableSafely` when scope/feature is disabled or throws completes normally without propagating.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test --no-pub test/features/sales/missed_demand_restock_notify_test.dart`
Expected: FAIL (missing `listReadyToNotify`, `markNotified`, `buildWhatsAppRestockUri`, `notifyAvailableSafely`).

- [ ] **Step 3: Extend `MissedDemandService` in `lib/features/sales/domain/services/missed_demand.dart`**

Keep all existing methods untouched. Normalize phone digits safely (reject non-digit strings shorter than 7 digits). Gate `listReadyToNotify()` on `AppCapability.viewReports` and `markNotified()` on `AppCapability.createSale` (matching `allocate()` under `ValueFeature.lostSales`). Check `notified_at == null` before listing and persist `notified_at` + `notified_channel` + history entry idempotently.

- [ ] **Step 4: Add post-commit non-blocking hook calls**

- In `lib/features/purchases/data/repositories/purchase_repository_impl.dart` immediately **after** `receivePurchase` DB transaction commits, invoke `unawaited(MissedDemandService.notifyAvailableSafely(productIds: ...))` with the received product IDs.
- In `lib/features/manufacturing/data/repositories/work_order_repository_impl.dart` immediately **after** `completeWorkOrder` DB transaction commits, invoke `unawaited(MissedDemandService.notifyAvailableSafely(productIds: [order.outputProductId]))`.
- Never call these inside the posting transaction itself.

- [ ] **Step 5: Add «جاهز لإشعار واتساب» UI section in `missed_demand_screen.dart` and banner in `purchase_detail_screen.dart`**

For each consented ready demand, provide one tap to copy/share the pre-filled WhatsApp message and `wa.me` link via existing `share_plus` / `Clipboard`, then confirm «تم الإشعار» (`markNotified`). Show a banner on `purchase_detail_screen.dart` when received items match open missed demands.

- [ ] **Step 6: Run missed-demand, purchase, and manufacturing tests**

Run: `flutter test --no-pub test/features/sales/missed_demand_test.dart test/features/sales/missed_demand_restock_notify_test.dart test/features/purchases/purchase_repository_test.dart test/features/manufacturing/`
Expected: PASS.

- [ ] **Step 7: Commit Task 4**

```powershell
git add lib/features/sales/domain/services/missed_demand.dart lib/features/purchases/data/repositories/purchase_repository_impl.dart lib/features/manufacturing/data/repositories/work_order_repository_impl.dart lib/features/sales/presentation/widgets/missed_demand_screen.dart lib/features/purchases/presentation/screens/purchase_detail_screen.dart test/features/sales/missed_demand_restock_notify_test.dart
git commit -m "feat(sales): notify consented missed-demand customers on restock"
```

---

### Task 5: Wave 1 Backup/Restore Round-Trip & Full Zero-Regression Gate

**Files:**
- Test: `test/features/backup/wave_1_commercial_records_backup_test.dart`

**Interfaces:**
- Consumes: `BackupSerializer`, `BackupDeserializer`, `AppDatabase` (`schemaVersion = 39`), plus `ParkedCartService`, `PriceTierService`, `MissedDemandService`.
- Produces: Proof that all Wave 1 `commercial_records` survive encrypted export + restore identically with intact financial ledgers and counters.

- [ ] **Step 1: Write round-trip test in `test/features/backup/wave_1_commercial_records_backup_test.dart`**

Seed a branch with: 1 `parked_carts` record, 1 `price_tiers` + 1 `customer_price_tiers` record, and 1 notified `missed_demands` record. Run `BackupSerializer.serialize` → restore into a fresh `AppDatabase.forTesting(...)` via `BackupDeserializer`. Assert exact payload equality for all 4 records, `PRAGMA user_version == 39`, and `PRAGMA integrity_check == 'ok'`.

- [ ] **Step 2: Run the new backup round-trip test**

Run: `flutter test --no-pub test/features/backup/wave_1_commercial_records_backup_test.dart`
Expected: PASS.

- [ ] **Step 3: Run full project verification gate**

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build windows --release --no-pub
flutter build apk --debug --no-pub
```
Expected: Zero analyzer errors, 100% test suite green, both Windows release and Android debug builds succeed.

- [ ] **Step 4: Commit Task 5 & verify branch ready for review/merge to `master`**

```powershell
git add test/features/backup/wave_1_commercial_records_backup_test.dart
git commit -m "test(backup): verify Wave 1 commercial records round-trip"
git status -sb
git log --oneline master..HEAD
```
Expected: Clean branch `feature/value-added-wave-1` with 5 focused commits ready for review and merge into `master`.
