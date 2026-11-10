# Mini Business OS — Inventory & Pricing Engine

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Inventory Principle

Never treat stock as only a mutable number.

Every change creates StockMovement.

---

# 2. Product Units

Each product has:

## Base Inventory Unit
Example:
- piece
- meter
- spool
- kilogram

## Purchase Units
Example:
- carton

## Sale Units
Example:
- piece
- dozen
- carton

---

# 3. Unit Conversion

Example:

1 carton = 100 spools

Purchase:
5 cartons

System stock:
+500 spools

---

# 4. Variable Measurement

For products like fabric rolls:

Roll 1 = 48m
Roll 2 = 52m
Roll 3 = 49.5m

System:
149.5m received

---

# 5. Product Unit Persistence

User defines product unit once.

The app remembers it automatically.

Changing base unit after posted movements requires controlled migration/approval.

---

# 6. Stock Movements

Types:
- opening
- purchase
- sale
- sale_return
- purchase_return
- damage
- loss
- adjustment_in
- adjustment_out
- transfer

---

# 7. Stock Adjustment

No direct overwrite.

If system says 97 and actual is 94:
- create adjustment -3
- require reason
- audit it

---

# 8. Stock Count

Supports:
- full
- category
- selected products
- blind count

After review:
- post adjustments

---

# 9. Damage & Waste

Reasons:
- damaged
- expired
- broken
- lost
- internal use
- other

---

# 10. Purchase Receipt

Purchase can record:
- supplier
- supplier invoice number
- invoice date
- product
- quantity
- unit
- cost

System:
- purchase invoice
- stock in
- supplier payable
- cost update

---

# 11. Separate Purchase & Receipt Internally

Architecture should allow:
- invoice 100 units
- received 70
- remaining 30

Even if MVP UI combines both.

---

# 12. Costing

Recommended MVP:
- Moving Weighted Average

Store:
- last purchase cost
- average cost
- historical purchase costs

---

# 13. Dynamic Pricing

Product stores:
- default selling price

It is a suggestion, not immutable.

User can edit price during sale.

---

# 14. Price Update UX

When sale price changed:
- use once
or
- update default product price

---

# 15. Price Snapshot

Historical invoice line stores actual selling price.

Future product price changes do not alter old invoices.

---

# 16. Price History

Track:
- timestamp
- old price
- new price
- user
- source

---

# 17. Customer Pricing

Possible hierarchy:

1. customer special price
2. last customer price
3. price list
4. default price

---

# 18. Price Lists

Optional advanced:
- retail
- wholesale
- VIP
- distributor

---

# 19. Minimum Selling Price

Optional:
- product minimum price

Below limit:
- approval required

---

# 20. Discount vs Price Edit

Track separately:
- original price
- manual price
- discount
- final price

---

# 21. Inventory Dashboard

- current stock
- stock value
- low stock
- out of stock
- top moving
- stock history

---
# 22. Quantity Precision

Do not use binary floating-point for fractional inventory quantities.

Each unit defines quantity precision.

Examples:

- Piece → scale 1
- Meter → scale 1000
- Kilogram → scale 1000

Example:

49.525 meter

Stored as:
- quantity_value = 49525
- quantity_scale = 1000

All:
- conversions
- stock movements
- counts
- returns
- costing calculations

must use deterministic decimal/fixed-scale arithmetic.

---

# V4.3 Precision, Ownership and Count Rules

Use contract §2 carrying-value precision and rational unit conversions. Existing integer averageCost fields are display projections; add inventoryValue in accounting precision. Base units cannot change after posting in MVP. Variable rolls record actual base meters; individual roll tracking is deferred. Negative tracked stock is blocked. Count freezes selected products and posts against a validated snapshot version (§7). V1 product/catalog/price records belong to a branch, not multiple offline writers. Sale returns restore original issued cost; supplier returns post a disclosed valuation adjustment (§5).
