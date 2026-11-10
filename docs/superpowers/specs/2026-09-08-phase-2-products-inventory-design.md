# Phase 2 Design Specification: Products, Units & Multi-Unit Inventory Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## Overview
Phase 2 establishes the product catalog, multi-unit conversions (piece, meter, spool, carton, etc.), and the immutable stock movement ledger for **Mini Business OS**. It is strictly compliant with:
- Zero floating-point math (`Money` in integer minor units, `Quantity` in fixed-scale integers).
- Beachhead market specialization: **Garment & Sewing Supplies** (`garment_supplies`), with extensible support for Supermarkets and Retail.
- Atomic stock ledger: Every stock change creates a `StockMovement`. No direct destructive overwrites.

---

## 1. Domain Entities & Value Objects

### 1.1 `Unit`
- `id`: String (UUID)
- `name`: String (Arabic primary, e.g. "قطعة", "متر", "بكرة", "كونة", "علبة", "دستة", "ثوب")
- `symbol`: String (e.g. "قطعة", "م", "بكرة", "دزينة")
- `scale`: int (1 for discrete items; 1000 for fractional items like meter or kg)

### 1.2 `Category`
- `id`: String (UUID)
- `name`: String (e.g. "خيوط ومفردات", "أزرار وكباسين", "سحابات", "أقمشة وبطانات", "كلف ودانتيل", "مستلزمات خياطة")
- `description`: String?

### 1.3 `Product`
- `id`: String (UUID)
- `merchantId`: String
- `name`: String (Arabic primary name)
- `sku`: String?
- `barcode`: String?
- `categoryId`: String?
- `baseUnit`: Unit
- `packagingUnits`: List<ProductPackagingUnit> (e.g. 1 علبة = 12 قطعة, 1 كرتونة = 100 بكرة)
- `defaultSellingPrice`: Money (minor units)
- `purchaseCost`: Money (minor units)
- `minSellingPrice`: Money?
- `trackStock`: bool (default true)
- `isActive`: bool (default true)

### 1.4 `ProductPackagingUnit`
- `id`: String (UUID)
- `productId`: String
- `unit`: Unit
- `conversionFactor`: int (multiplier relative to base unit)
- `barcode`: String?
- `sellingPrice`: Money? (optional price override for this package)

### 1.5 `StockLevel`
- `productId`: String
- `productName`: String
- `branchId`: String
- `currentQuantity`: Quantity (base unit scale)
- `baseUnit`: Unit
- `averageCost`: Money (Moving Weighted Average)
- `lastCost`: Money
- `updatedAt`: DateTime

### 1.6 `StockMovement`
- `id`: String (UUID)
- `merchantId`: String
- `branchId`: String
- `productId`: String
- `movementType`: StockMovementType
  - `opening` (رصيد افتتاحي)
  - `purchase` (توريد / شراء)
  - `sale` (صرف مبيعات)
  - `saleReturn` (مرتجع بيع)
  - `purchaseReturn` (مرتجع شراء)
  - `damage` (تالف / هالك)
  - `loss` (عجز / مفقود)
  - `adjustmentIn` (تسوية جردية - زيادة)
  - `adjustmentOut` (تسوية جردية - عجز)
  - `transfer` (تحويل بين الفروع)
- `quantity`: Quantity (signed or magnitude with direction)
- `unitCost`: Money
- `referenceType`: String? (`initial_stock`, `invoice`, `manual_adjustment`, `stock_count`)
- `referenceId`: String?
- `notes`: String? (سبب التلف أو التسوية)
- `createdAt`: DateTime
- `createdByUserId`: String?

---

## 2. Database Schema (Drift 2.x)

```dart
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get description => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Units extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get name => text().withLength(min: 1, max: 50)();
  TextColumn get symbol => text().withLength(min: 1, max: 20)();
  IntColumn get scale => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get baseUnitId => text().references(Units, #id)();
  IntColumn get defaultSellingPrice => integer()(); // minor units
  IntColumn get purchaseCost => integer()(); // minor units
  IntColumn get minSellingPrice => integer().nullable()();
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class ProductUnits extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get unitId => text().references(Units, #id)();
  IntColumn get conversionFactor => integer()(); // e.g. 1 carton = 100 spools -> 100
  TextColumn get barcode => text().nullable()();
  IntColumn get sellingPrice => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class StockLevels extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get productId => text().references(Products, #id)();
  Int64Column get currentQuantityValue => int64()();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  IntColumn get averageCost => integer().withDefault(const Constant(0))();
  IntColumn get lastCost => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get movementType => text()();
  Int64Column get quantityValue => int64()(); // Signed rawValue
  IntColumn get quantityScale => integer()();
  IntColumn get costPrice => integer()(); // minor units
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get createdByUserId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
```

---

## 3. Repositories & Business Rules

### 3.1 `ProductRepository`
1. `seedDefaultsForPreset(BusinessPreset preset, String merchantId)`: Pre-populates relevant standard units and categories on first activation.
2. `saveProduct(...)`: Creates or updates product, packaging units, and if opening stock is provided, atomically calls `InventoryRepository.recordOpeningStock(...)` inside a transaction.
3. `searchProducts(String query, {String? categoryId})`: Search by name (Arabic prefix/contains) or exact barcode.

### 3.2 `InventoryRepository`
1. **Ledger Invariant:** Direct stock updates are prohibited. Every balance mutation is accompanied by a `StockMovements` row.
2. `adjustStock(...)`: Computes `delta = actual - current`. Creates `StockMovement` with type `adjustmentIn` or `adjustmentOut`, sets notes, updates `StockLevels`, and writes an `AuditLog`.
3. `recordDamage(...)`: Creates `StockMovement` with type `damage`, reason notes, decrements `StockLevels`, and writes an `AuditLog`.
4. `calculateMovingAverageCost(...)`:
   `newAvg = (oldQty * oldAvg + inQty * inCost) / (oldQty + inQty)` using deterministic integer math.

---

## 4. UI/UX Architecture
1. **Desktop & Mobile Responsive:**
   - On Desktop: Sidebar navigation to "المنتجات" and "المخزون".
   - On Mobile: Accessible via Drawer/Navigation.
2. **Products List Screen (`ProductsListScreen`):**
   - Live search by name or barcode scanner simulation.
   - Category filter pills.
   - Product item card showing name, category, selling price, current stock with unit badge, and packaging options.
   - Quick "إضافة منتج" dialog/screen.
3. **Product Add/Edit Dialog (`ProductFormScreen`):**
   - Clean Arabic input with validation.
   - Base Unit selector with preview of precision.
   - Option to add secondary packaging units (e.g. علبة تحتوي على 12 قطعة مع سعر الجملة/العلبة).
   - Opening stock & cost inputs.
4. **Inventory & Stock Movements Ledger (`InventoryScreen`):**
   - Summary cards: إجمالي قيمة المخزون، أصناف قاربت على النفاد، عدد الأصناف المتوفرة.
   - Stock balance view with low-stock badges.
   - History tab: Real-time ledger of movements (`StockMovements`).
   - Action dialog: "تسوية مخزون / تسجيل هالك" requiring actual count and reason.
