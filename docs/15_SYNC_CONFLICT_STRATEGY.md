# Mini Business OS — Sync & Conflict Strategy

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. V1 Goal

Avoid distributed-system complexity by limiting operational writers.

---

# 2. V1 Writer Rule

Per branch:
- one active Operational Device/writer

Owner devices:
- read-mostly
- approvals only

Admin:
- control-plane only

This structure eliminates most simultaneous offline business-data edits.

---

# 3. Local First Commit

Business transaction flow:

1. Validate locally
2. Write business effects AND sync event/outbox record in one database transaction
3. Commit that transaction atomically
4. Return success to cashier
5. Sync asynchronously

---

# 4. Outbox Pattern

Each pending cloud operation contains:
- event_id
- entity_id
- merchant_id
- branch_id
- operation
- entity_version
- created_at
- retry_count
- status

---

# 5. Idempotency

Every posted transaction uses a stable unique ID.

Cloud writes must be idempotent.

Retrying the same sale must not create duplicate invoices.

---

# 6. Immutable Posted Events

Prefer append-only events for:
- posted sales
- payments
- stock movements
- returns
- approvals

Corrections create new corrective events instead of overwriting history.

---

# 7. Mutable Master Data

Examples:
- product name
- customer phone
- default product price

V1 conflict policy:
- primary operational device is authoritative for branch operational master-data edits
- server rejects stale updates when version mismatch is detected
- user/admin receives conflict diagnostic if required

---

# 8. Versioning

Mutable synced records should include:
- version
or
- updated_at + server conflict check

Do not silently overwrite newer server state.

---

# 9. Owner Freshness

Owner screens must show:
- last successful sync
- branch online/offline status

Never present stale numbers as guaranteed live.

---

# 10. Offline Approval

Local manager approvals sync as events.

Remote owner approval requires connectivity.

Emergency overrides are local audited events that sync later.

---

# 11. Future Multi-Writer

Before enabling multiple operational devices in one branch, design:
- stock reservation/oversell policy
- invoice sequence strategy
- concurrent shift handling
- master-data conflict resolution
- event ordering
- server reconciliation

Do not enable it only by removing a feature flag.

---
# 12. Owner Control Editing Rule

Owner Control cannot directly edit operational master data in V1.

It can sync:
- approval decisions
- acknowledgements
- control-plane-safe owner actions explicitly supported by the product

It cannot directly sync:
- product edits
- price master edits
- stock quantity edits
- posted invoice edits

This keeps the operational device authoritative.

---

# 13. Employee Revocation While Offline

A remote employee disable cannot be enforced until the operational device reconnects.

On reconnect:
1. fetch revocation/auth state before allowing new operations
2. if active employee is disabled, lock session
3. keep locally committed transactions
4. flag any transaction created after server `disabled_at` and before revocation receipt

This window must be visible to Owner/Admin audit tools.

---

# V4.3 Transaction and Recovery Protocol

Contract §9–11 specifies atomic local outbox and server bundle ingestion, stable-ID/payload-hash deduplication, dependency ordering/device sequence, acknowledged read-model watermark, branch-owned master data and epoch retirement/quarantine. Retired writer events require recovery review rather than automatic posting. Employee revocation events are preserved and flagged; device revocation has restricted recovery intake. Device timestamps alone do not prove the revocation window. Cached entitlement expiry/grace and clock rollback rules are explicit in the contract.
