# Phase 11 Design Specification: Cloud Sync & Outbox Pattern

## 1. Overview & Objectives
Phase 11 implements an offline-first cloud synchronization subsystem for Mini Business OS based on the Outbox Pattern. It bridges the local Drift SQLite database with the cloud backend (Supabase / REST) without blocking the cashier or degrading offline operational performance.

Key Goals:
1. **Local-First Commit**: Transactions commit locally in sub-seconds.
2. **Reliable Outbox Pattern**: Every local write generates an atomic outbox event row in SQLite.
3. **Idempotent Delivery**: Re-transmissions and retries never duplicate invoices, stock movements, or financial ledger entries.
4. **Single-Writer Operational Rule**: A branch has one authoritative operational writing device at any time, eliminating split-brain distributed conflict hazards.
5. **Unified Cloud Abstraction**: `CloudSyncClient` abstraction supporting mock test environments and real Supabase deployments.
6. **Live Sync UX**: Real-time sync status badge and diagnostic sheet in the UI.

---

## 2. Architecture & Data Model

### 2.1 Sync Outbox Table (`sync_outbox`)
Added to `AppDatabase` (`schemaVersion = 2` with smooth migration):
- `id: Text (UUID v4, PK)`
- `merchant_id: Text (Indexed)`
- `branch_id: Text (Nullable, Indexed)`
- `entity_type: Text` (`sale`, `payment`, `stock_movement`, `customer`, `product`, `expense`, `cash_shift`, `return`, `approval`)
- `entity_id: Text`
- `operation: Text` (`insert`, `update`, `delete`)
- `payload: Text (JSON)`
- `version: Integer` (Default 1)
- `status: Text` (`pending`, `syncing`, `synced`, `failed`)
- `retry_count: Integer` (Default 0)
- `last_error: Text (Nullable)`
- `created_at: DateTime`
- `synced_at: DateTime (Nullable)`

### 2.2 Atomic Local Commit
All existing database mutating repositories (e.g. Sales, Parties, Inventory, Shifts, Returns, Expenses) write their domain rows and the corresponding `sync_outbox` entry inside a single atomic SQLite transaction:
```dart
await db.transaction(() async {
  // 1. Insert/Update entity
  await db.into(db.sales).insert(...);
  // 2. Insert outbox event
  await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(...));
});
```

---

## 3. Push & Pull Engines

### 3.1 Push Pipeline (`SyncEngine.pushPending()`)
1. Reads pending items (`status == 'pending'`) ordered by `created_at ASC`, limited to batch size (50).
2. Updates their status to `'syncing'`.
3. Calls `CloudSyncClient.pushBatch(events)`.
4. On success: marks rows as `status = 'synced'` and updates `synced_at = DateTime.now()`.
5. On transient failure (network/timeout): increments `retry_count`, resets status to `'pending'`, and calculates next retry timestamp using exponential backoff (5s, 15s, 30s, 60s, max 300s).
6. On permanent failure: marks status as `'failed'` with `last_error`.

### 3.2 Pull Pipeline (`SyncEngine.pullUpdates()`)
1. Retrieves `last_pulled_at` timestamp.
2. Calls `CloudSyncClient.pullDelta(merchantId, branchId, since: lastPulledAt)`.
3. Applies remote delta updates:
   - Remote approvals (approves/rejects pending approval requests on POS).
   - Staff revocations (locks active sessions if cashier was disabled remotely).
   - Master data delta (product prices, customer details).
4. Updates local `last_pulled_at`.

---

## 4. Conflict Resolution Rules (as per docs/15_SYNC_CONFLICT_STRATEGY.md)
1. **Append-Only Immutability**: Financial transactions, stock movements, and invoices are append-only. Corrections create new corrective events; history is never overwritten.
2. **Master Data Authority**: The operational branch device is authoritative for branch operational state. Conflicting edits resolve in favor of the active cashier shift unless a higher-priority admin/owner lock is enforced.
3. **Offline Staff Revocation**: Locally committed transactions remain valid; on reconnect, if the active employee is disabled, the cashier session is locked immediately for future operations.

---

## 5. UI Presentation Layer
1. `SyncStatusBadge`:
   - Green: All synced (0 pending).
   - Yellow/Animated: Syncing (N events pending).
   - Grey/Amber: Offline queue (N events pending).
   - Red: Sync alert / errors.
2. `SyncStatusSheet`:
   - Shows network status, pending count, last sync timestamp, and "مزامنة الآن" (Sync Now) button.
   - Real-time list of recent outbox events.
3. `SyncCubit` & `SyncState`:
   - Reactively streams outbox counts from SQLite and connectivity changes.
