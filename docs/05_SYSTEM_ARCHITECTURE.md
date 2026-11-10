# Mini Business OS — System Architecture v4.1

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Architecture

```text
[ Windows Merchant App ]    [ Android Merchant App ]
           |                         |
           └────── Local DB ─────────┘
                     |
                Sync Engine
                     |
               Cloud Backend
             /               \
    Owner Remote           Admin Web
```

---

# 2. Recommended Stack

## Merchant Client
Flutter

## Desktop
Flutter Windows

## Local DB
Drift + SQLite

## State Management
Cubit/BLoC

## Cloud
Supabase recommended for MVP

## Push
Firebase Cloud Messaging

## Crash Reporting
Firebase Crashlytics

## Admin
Web app

---

# 3. Multi-Tenant Model

One backend.

Every cloud record belongs to:
- merchant_id

Branch-scoped records also include:
- branch_id

---

# 4. Merchant Hierarchy

```text
Merchant
├── Branch
│   ├── Users
│   ├── Devices
│   ├── Shifts
│   └── Transactions
└── Owner
```

---

# 5. Local-First Rule

Operational transactions:
1. Save local
2. Commit locally
3. Queue sync
4. Sync in background

The cashier must not wait for cloud response to complete normal sale.

---

# 6. V1 Device Strategy

Recommended:

## One primary operational device per branch
+
## Owner/Viewer devices

Reason:
Avoid multi-writer offline inventory conflicts in V1.

---

# 7. Future Multi-Device

Later support:
- online multi-cashier
- advanced conflict handling
- sync coordination

---

# 8. Syncable Entities

Priority:
- sales
- purchases
- payments
- expenses
- stock movements
- approvals
- shift summaries
- dashboard aggregates

---

# 9. Authentication

Distinguish:
- merchant users
- admin users

Never share same authorization model.

---

# 10. Device Activation

Device flow:
1. App installed
2. Unactivated state
3. Admin generates activation token
4. Device redeems token
5. Device linked to merchant + branch
6. Token invalidated

---

# 11. Owner Pairing

Operational device can generate temporary QR/code for owner pairing.

Token:
- one-time
- short-lived
- scoped

---

# 12. Tenant Security

Every tenant-owned table:
- merchant_id

Every branch-owned row:
- branch_id

Authorization:
- server-side
- RLS
- role checks

---

# 13. Admin Control Plane

Controls:
- merchant lifecycle
- subscription
- branches
- devices
- messages
- errors
- feature flags
- audit

Does not equal arbitrary remote device control.

---

# 14. Entitlements

Client receives signed entitlement:
- merchant
- plan
- features
- max branches
- max devices
- state
- expiry

Cached locally.

---

# 15. Offline Subscription

If network unavailable:
- cached entitlement remains valid until expiry
- grace logic applies
- no per-sale cloud check

---

# 16. Money & Inventory Integrity

Use database transactions for:
- sale commit
- purchase commit
- return
- exchange
- payment
- stock adjustment
- shift close

---

# 17. Future Cloud Migration

Cloud provider must sit behind repositories/services.

Do not place Supabase calls directly in UI.

---

# 18. Failure Strategy

## Cloud Down
Local business continues.

## Sync Error
Queue retry.

## Owner App Offline
Shows last sync timestamp.

## Subscription Expired
Grace/restricted according to policy.

## Device Revoked
Cloud access blocked; local data preserved.

---

# 19. Core Architecture Rule

> The cloud manages the service; the local app protects continuity of business.

---
# 20. V4 Operational Session Architecture

V1 branch rule:

```text
Branch
└── Primary Operational Device
    └── One Active Staff Session
```

Many employee profiles can exist, but only one operational staff session writes business transactions on that device at a time.

This resolves the distinction between:
- many users
- one operational writer

---

# 21. Cloud vs Local Identity

## Cloud identities
Used for:
- Owner Remote
- Remote Manager
- Admin

## Local operational identities
Used for:
- Cashier
- in-store staff

Local staff actions still carry:
- employee_id
- branch_id
- device_id
- shift_id

and sync with the transaction.

---

# 22. Conflict Strategy Summary

V1 prevents most hard conflicts structurally:

- one operational writer per branch
- posted transactions append-only
- UUID/ULID IDs
- idempotency keys for sync
- Owner devices do not edit core transactions
- Admin operates control-plane data

Detailed rules are defined in `15_SYNC_CONFLICT_STRATEGY.md`.

---

# 23. Activation Token Security

Default activation:
- cryptographically random token
- 10-minute expiry
- one-time use
- attempt limit
- rate limiting
- server-side validation
- scoped to merchant_id + branch_id + activation_type

Manual activation codes must have high entropy and must not be short numeric PINs.

---
# 24. Owner Control Conflict Boundary

Owner Control in V1 does not mutate operational master data.

Therefore:
- Product edits → Operational Device
- Default price edits → Operational Device
- Stock adjustments → Operational Device
- Posted transaction corrections → Operational Device

Owner Control may create approval decisions and other explicitly supported control events only.

---

# 25. Authorization Revocation Reconciliation

When a device reconnects:

Priority order:
1. refresh device status
2. refresh employee/role revocations
3. refresh entitlement status
4. process normal sync queue

If active employee is disabled:
- stop new writes immediately after refresh
- lock the active session
- preserve already-committed local transactions

Transactions with:
`local_created_at > server_disabled_at`
and created before revocation was received must be flagged as `revocation_window = true` for audit.

They are not silently deleted or rewritten.

---

# 26. Solo Owner Writer

If the active operational profile maps to Owner:
- Owner permissions are authoritative locally
- remote self-approval is bypassed
- sensitive actions still create audit events

---

# V4.3 Architecture Corrections

Operational SQLite stores are separate per device, not a database shared between Windows and Android. One writer per branch does not prevent merchant-wide master-data collisions: V1 therefore uses branch-owned product/party records and read-only merchant templates. All posting use-cases enforce permissions and atomically persist the complete business bundle plus outbox. Server ingestion applies the bundle and read-model watermark atomically. Writer epochs and restricted recovery intake preserve history after revocation/replacement. See contract §8–11 for exact boundaries.

Cloud device credentials identify an authorized branch writer and must not impersonate a cloud Owner/Admin. Server validates all supplied actor and child-row tenant/branch relationships. PIN validation is local; its presence alone is not server authorization.
