# Mini Business OS — Flutter Implementation SOP v4.2

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Objective

Build a production-minded cross-platform merchant system using Flutter with local-first architecture and cloud sync.

---

# 2. Platforms

Merchant:
- Android
- Windows

Admin:
- Web

---

# 3. Recommended Stack

- Flutter
- Cubit/BLoC
- GoRouter
- Drift/SQLite
- Supabase
- Firebase Cloud Messaging
- Firebase Crashlytics

---

# 4. Architecture

```text
lib/
  app/
  core/
    database/
    sync/
    auth/
    entitlements/
    diagnostics/
    money/
    inventory/
    approvals/
  features/
    onboarding/
    dashboard/
    products/
    customers/
    suppliers/
    sales/
    purchases/
    payments/
    expenses/
    inventory/
    returns/
    exchanges/
    shifts/
    reports/
    support/
    settings/
```

---

# 5. Core Rules

- no business logic in widgets
- no direct cloud calls from UI
- local DB primary for operations
- backend behind repositories
- every critical write atomic
- no float for money
- posted financial transactions immutable by default

---

# 6. Money

Use:
- integer minor units
or
- decimal-safe representation

---

# 7. IDs

Use UUID/ULID locally.

---

# 8. Sync Engine

Each syncable record:
- id
- merchant_id
- branch_id
- created_at
- updated_at
- deleted_at/tombstone
- sync_status

Queue:
- pending
- syncing
- synced
- failed

---

# 9. Sync Priority

Phase 1:
- sales
- purchases
- payments
- expenses
- stock movements
- approvals
- shift summaries

---

# 10. Local Transaction Example

Sale commit:
1. create sale
2. create sale items
3. create payments
4. create stock movements
5. update local aggregates
6. insert durable outbox event inside the SAME database transaction
7. commit all document, ledger, audit, projection and outbox writes atomically
8. dispatch committed outbox asynchronously; retry with stable event ID

Rollback on failure.

---

# 11. Device Activation

Implement:
- unactivated state
- one-time token redemption
- merchant binding
- branch binding
- device registration

---

# 12. Owner Pairing

Temporary QR/code:
- short expiry
- one-time use
- role-scoped

---

# 13. Entitlement Service

Handles:
- plan
- features
- status
- expiry
- grace
- restricted mode

Never delete local data.

---

# 14. Approval Service

Handles:
- rule evaluation
- local approval
- remote request
- final decision
- audit

---

# 15. Adaptive UI

## Mobile
Touch-first.

## Desktop
Keyboard-first.

Share business Cubits, not identical widgets.

---

# 16. Testing Strategy

## Unit
- money
- discounts
- price limits
- balances
- stock conversion
- payment allocation

## Database
- sale
- purchase
- return
- exchange
- correction
- shift close

## Sync
- offline queue
- retry
- duplicate prevention
- owner refresh

## Security
- tenant isolation
- branch isolation
- admin boundaries

---

# 17. Development Phases

## Phase 0
Foundation

## Phase 1
Merchant + Branch + Device Activation

## Phase 2
Products + Units + Inventory

## Phase 3
Customers + Suppliers

## Phase 4
Sales + Payments

## Phase 5
Purchases + Payables

## Phase 6
Receipts + Disbursements + Expenses + Transfers + Shifts

## Phase 7
Returns + Exchanges + Corrections

## Phase 8
Roles + Approvals (enforcement hooks exist from the first posting use-case)

## Phase 9
Owner Remote + Pulse + Decision Inbox (Android/iOS)

## Phase 10
Admin Dashboard + Subscription Operations (production activation/entitlements exist from Phase 1)

## Phase 11
Recovery + Replacement + Reporting/Export + End-to-End Release QA (sync develops throughout)

---

# 18. Definition of Done

Feature is done only if:
- mobile tested
- desktop tested
- RTL tested
- offline behavior tested
- loading/error/empty states exist
- business rules tested
- audit considered
- sensitive data not logged
- sync behavior defined

---
# 19. V4 Precision Rule

## Money
Never store money using binary floating point.

## Quantity
Never use binary floating point for stock quantities that may be fractional.

Use:
- fixed-scale integers
or
- deterministic decimal representation

Unit configuration defines allowed precision.

---

# 20. Operational Staff Authentication

Cashier/staff V1:
- local employee profile
- secure PIN verification
- one active operational session

Owner/Remote Manager:
- cloud authentication

Never store plaintext PINs.

---

# 21. Activation Security Implementation

Activation must include:
- cryptographically secure random token
- default 10-minute TTL
- one-time redemption
- server-side rate limiting
- maximum attempts
- replay protection
- merchant/branch/type binding

---

# 22. Payment Integration Scope

Do not add bank/wallet SDKs in MVP unless explicitly approved.

Payment method labels are manual records.

---

# 23. Tax Architecture

Create a TaxCalculator abstraction supporting:
- enabled/disabled
- rate
- inclusive/exclusive
- taxable/exempt

Do not couple invoice calculation directly to ETA APIs.

ETA integrations should be separate adapters in future.

---

# 24. Backup & Restore

Implement backup version metadata:
- product_version
- schema_version
- merchant_id
- created_at
- checksum/integrity marker

Restore:
1. validate
2. warn user
3. create safety backup
4. restore transactionally where possible
5. verify counts/integrity

---
# 25. Authorization Refresh Priority

On reconnect, before enabling new operational actions:

1. device revocation check
2. employee status/role refresh
3. entitlement refresh
4. normal outbox sync

If active employee is revoked:
- lock session
- block new writes
- retain committed local records
- mark revocation-window records for audit

---

# 26. Owner Control Mutation Boundary

Do not expose repositories/use-cases for product/price/stock master edits from Owner Control in V1.

Owner Control write capabilities should be explicitly allow-listed.

---

# 27. Backup Export UX

Use platform-native APIs:
- Windows file picker / Save As
- Android Storage Access Framework-compatible picker/share
- iOS Files/share sheet

Do not introduce cloud-drive SDK dependencies in MVP solely for backup export.

---
# 28. Product Simplicity Engineering Rules

## Do Not Mirror the Database into Forms

A table with many columns does not justify a form with many fields.

Presentation models should expose only what the user needs for the current action.

## Progressive Disclosure

Implement:
- essential fields
- contextual defaults
- advanced options collapsed

## Merchant Language Layer

UI copy should map technical concepts to merchant language.

Examples:
- receivable → ليا
- payable → عليا
- collection → قبضت / تحصيل
- supplier payment → دفعت
- expense → صرفت

Domain code remains precise; UI copy remains simple.

## Quick Action Architecture

Support entry points for:
- sale
- purchase
- collection
- supplier payment
- expense

without forcing navigation through module hierarchies.

---

# 29. Owner Pulse Implementation

Owner Pulse should use a dedicated read model/aggregate optimized for:

- today's sales
- today's collections
- today's expenses
- total receivables
- total payables
- attention count
- freshness

Do not calculate expensive dashboard aggregates repeatedly in widgets.

Prepare local/cloud read models as architecture requires.

---

# 30. Decision Inbox Implementation

Decision Inbox should combine normalized attention items from:
- approval requests
- shift variance
- overdue receivables
- critical low stock
- large returns
- unusual expenses
- revocation audit items
- sync/branch health when important

Use a clear attention-item contract instead of coupling the UI to every domain table.

---

# 31. Commercial Memory

When implementing sale/customer flows, preserve query paths for:
- last customer/product price
- recent payments
- recent invoices
- balance
- overdue status

Optimize indexes accordingly.

---

# 32. UX Performance Budget

Common workflows must feel immediate.

Prioritize:
- fast product search
- fast customer search
- numeric input
- minimal navigation
- keyboard shortcuts on Windows
- minimal rebuilds on Flutter

Measure before adding ornamental dashboard UI.

---

# 33. Updated Phase Priority

The implementation plan should ensure these differentiators are not postponed to final polish:

- Quick Actions → alongside core transaction flows
- Customer/Supplier balance visibility → alongside receivables/payables
- Owner Pulse → Owner phase
- Decision Inbox → approvals + Owner phase
- Data freshness → sync + Owner phase
- Business Preset defaults → onboarding/product setup
- Last customer price → sales/customer phase
- WhatsApp-ready statement/share abstractions → customer/communication phase

These are product capabilities, not post-MVP visual enhancements.

---

# V4.3 Mandatory Implementation Order and Schema

Use contract §13 for phase numbering/dependencies. Implement posting authorization, outbox, tenant/branch scope, migrations and idempotent backend ingestion alongside each transaction module. Phase 8 completes policy UI/remote workflow; it does not introduce security for the first time. Add schema migrations for carrying value precision, rational conversion snapshots, MoneyAccountMovement, allocations/schedules, line tax snapshots, InvoiceRevision, EmployeeBranchMembership, policy overrides, approval consumption, writer epochs and sync watermarks before dependent use-cases. Verify supported upgrades against real prior schema fixtures; rerunning code generation is not migration validation.
