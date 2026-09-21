# Phase 12 Design Specification: Owner Remote Experience & Decision Inbox

## 1. Overview & Business Context

Phase 12 delivers the **Owner Remote Experience & Decision Inbox** for **Mini Business OS**. 
As defined in **PRD v4.2** (`FR-022`, `FR-023`, `FR-030`, `FR-033`, `FR-034`, `FR-038`, `FR-039`, `FR-044`), this subsystem provides business owners with a clear, fast, and actionable control surface across multiple operational branches without ERP complexity.

### Core Philosophy
1. **Merchant Language First**: Actionable business metrics (*مبيعات اليوم*, *المقبوض*, *ليا*, *عليا*, *محتاج انتباهك*).
2. **Offline-First with Data Freshness**: Data renders immediately from local Drift SQLite storage with transparent timestamps indicating cloud freshness (e.g. *محدث الآن*, *منذ 3 دقائق*, *غير متصل*).
3. **Decisive Inbox**: Exceptions requiring owner attention (discount overrides, high credit sales, large expenses, unusual refunds) are centralized into a single high-priority inbox with one-click approvals for routine items and PIN confirmation for sensitive items.
4. **Non-Destructive & Read-Mostly**: In compliance with `FR-033`, the Owner Remote shell does not directly manipulate stock ledgers or historical invoices; it inspects metrics, monitors branches, and acts on exception requests.
5. **Dual Experience & Mode Switcher**: Users can seamlessly toggle between the Operational Branch Cashier shell and the Owner Remote Control shell on any device.

---

## 2. Architecture & Layering

```
lib/features/owner/
├── domain/
│   ├── models/
│   │   ├── owner_pulse_metrics.dart
│   │   ├── branch_pulse_summary.dart
│   │   ├── decision_item.dart
│   │   └── data_freshness.dart
│   └── repositories/
│       └── owner_remote_repository.dart
├── data/
│   └── repositories/
│       └── owner_remote_repository_impl.dart
└── presentation/
    ├── cubit/
    │   ├── owner_pulse_cubit.dart
    │   ├── owner_pulse_state.dart
    │   ├── decision_inbox_cubit.dart
    │   └── decision_inbox_state.dart
    └── widgets/
        ├── owner_shell_screen.dart
        ├── owner_pulse_view.dart
        ├── decision_inbox_view.dart
        ├── owner_branches_view.dart
        ├── data_freshness_badge.dart
        ├── app_mode_switcher.dart
        └── owner_pin_confirm_dialog.dart
```

---

## 3. Domain Layer

### 3.1 `OwnerPulseMetrics`
Aggregates commercial status across all branches or a filtered branch:
- `totalSalesToday`: Minor units (e.g., piasters / cents).
- `salesCountToday`: Number of sales transactions completed today.
- `totalCollectionsToday`: Cash & bank collected today from sales and receipts.
- `totalExpensesToday`: Operating expenses disbursed today.
- `totalReceivables`: Current outstanding debts owed by customers (*ليا*).
- `totalPayables`: Current debts owed to suppliers (*عليا*).
- `totalCashInDrawers`: Current cash balance across active branch shifts and cash drawers.
- `branchSummaries`: List of `BranchPulseSummary` objects.
- `freshness`: `DataFreshness` metadata (timestamp, connection state).

### 3.2 `BranchPulseSummary`
Per-branch status snapshot:
- `branchId`: Unique branch identifier.
- `branchName`: Human-readable branch name.
- `salesToday`: Minor units.
- `activeCashierName`: Name of staff member currently on duty (if open shift).
- `hasActiveShift`: Whether a cash shift is currently open.
- `pendingApprovalsCount`: Number of unresolved approval requests for this branch.
- `lastSyncAt`: Timestamp of last sync event.
- `isOnline`: Whether the branch device is currently reachable.

### 3.3 `DecisionItem`
Unifies approval requests and operational anomalies:
- `id`: Approval request identifier (UUID).
- `branchId`: Branch originating the request.
- `branchName`: Name of the branch.
- `requesterId`: Staff user ID requesting the exception.
- `requesterName`: Staff user name.
- `category`: `DecisionCategory` (`discountOverride`, `creditLimitOverride`, `largeExpense`, `unusualReturn`, `shiftVariance`).
- `title`: Short title (e.g., *طلب خصم 25%*).
- `description`: Detailed explanation or customer context.
- `requestedValue`: Minor units involved (or percentage).
- `thresholdLimit`: Minor units permitted by default staff policy.
- `isSensitive`: Boolean flag indicating if this exceeds standard thresholds and requires Owner PIN confirmation.
- `createdAt`: DateTime.
- `status`: `DecisionStatus` (`pending`, `approved`, `rejected`).
- `resolutionNote`: Note or rejection reason if resolved.
- `resolvedBy`: User ID who approved/rejected.
- `resolvedAt`: DateTime when action was taken.

### 3.4 Sensitivity Engine Rules
A decision is categorized as **Sensitive (`isSensitive = true`)** when:
1. Discount amount > 15% of invoice or > 200 EGP (20,000 minor units).
2. Credit limit breach > 3,000 EGP (300,000 minor units).
3. Expense disbursement > 1,000 EGP (100,000 minor units).
4. Return without invoice or return value > 1,500 EGP (150,000 minor units).
Otherwise, the item is routine and supports instant 1-tap approval.

### 3.5 `OwnerRemoteRepository`
Contract interface:
- `Future<OwnerPulseMetrics> getPulseMetrics(String merchantId, {String? branchId});`
- `Stream<OwnerPulseMetrics> watchPulseMetrics(String merchantId, {String? branchId});`
- `Future<List<DecisionItem>> getPendingDecisions(String merchantId, {String? branchId});`
- `Stream<List<DecisionItem>> watchPendingDecisions(String merchantId, {String? branchId});`
- `Future<List<DecisionItem>> getResolvedDecisions(String merchantId, {int limit = 30});`
- `Future<void> approveDecision({required String merchantId, required String decisionId, required String approvedByUserId, String? note});`
- `Future<void> rejectDecision({required String merchantId, required String decisionId, required String rejectedByUserId, required String reason});`
- `Future<bool> verifyOwnerPin(String merchantId, String pin);`

---

## 4. Data Layer & Outbox Synchronization

### 4.1 Local Query Aggregation
- `OwnerRemoteRepositoryImpl` directly queries Drift SQLite tables:
  - `sales` & `saleItems`: Calculates today's sales and counts within start of day.
  - `cashShifts` & `cashMovements`: Aggregates collections, expenses, and drawer totals.
  - `parties`: Aggregates customer balances (`receivables`) and supplier balances (`payables`).
  - `approvalRequests`: Feeds the Decision Inbox.
  - `merchantUsers`: Verifies Owner PIN using `StaffAuthService`.

### 4.2 Atomic Decision Resolution & Outbox Enqueue
When `approveDecision` or `rejectDecision` is called:
1. Executes an atomic transaction on Drift `AppDatabase`:
   - Updates `approvalRequests` row status to `'approved'` or `'rejected'`.
   - Inserts audit entry in `approvalActions` with reviewer ID, timestamp, and notes.
2. Enqueues a `SyncEvent` into `sync_outbox`:
   - `entityType`: `'approval_action'`
   - `operation`: `'insert'`
   - `payload`: JSON containing `requestId`, `status`, `reviewerId`, and `note`.
3. If online, triggers immediate background sync via `SyncRepository.syncAll()` so the branch POS updates without delay.

---

## 5. State Management

### 5.1 `OwnerPulseCubit`
- State: `OwnerPulseState` (`status`: initial, loading, loaded, error; `metrics`: `OwnerPulseMetrics?`; `selectedBranchId`: `String?`; `isRefreshing`: `bool`).
- Methods:
  - `loadMetrics({bool refresh = false})`
  - `selectBranch(String? branchId)`
  - `refresh()`: Re-fetches local metrics and triggers cloud sync pull.

### 5.2 `DecisionInboxCubit`
- State: `DecisionInboxState` (`status`: initial, loading, loaded, error; `pendingDecisions`: `List<DecisionItem>`; `resolvedDecisions`: `List<DecisionItem>`; `actionLoadingId`: `String?`; `errorMessage`: `String?`).
- Methods:
  - `loadDecisions()`
  - `approve(String decisionId, {String? pin, String? note})`
  - `reject(String decisionId, {required String reason})`

---

## 6. Presentation Layer & UX Components

### 6.1 `OwnerShellScreen`
Adaptive shell (mobile BottomNavigationBar, desktop NavigationRail):
- Tab 1: **نبض المالك (`OwnerPulseView`)**
- Tab 2: **صندوق القرارات (`DecisionInboxView`)** with a reactive badge counter for pending items.
- Tab 3: **الفروع (`OwnerBranchesView`)**
- Top `AppBar`:
  - Business title + *وضع المالك عن بُعد*.
  - `DataFreshnessBadge`: Indicates live status with formatted relative time and manual sync trigger.
  - `AppModeSwitcher`: Button to toggle to Cashier POS mode.

### 6.2 `OwnerPulseView`
- Branch selector filter chip.
- Primary card: Today's sales with big numeric styling.
- Merchant language cards grid:
  1. *المقبوض* (Collections)
  2. *ليا* (Customer receivables)
  3. *عليا* (Supplier payables)
  4. *الخزينة والبنك* (Liquidity)
- *محتاج انتباهك* alert banner when pending decisions exist.

### 6.3 `DecisionInboxView`
- Segmented tabs: *بانتظار القرار* (Pending) & *سجل القرارات* (Resolved history).
- Decision cards with color-coded category badges.
- Sensitive action pill (*يتطلب تأكيد الرمز*).
- Action buttons: Quick Approve (green), Reject (red/outlined).

### 6.4 `OwnerPinConfirmDialog`
- Modal dialog with 4-digit PIN input and Arabic numeric keypad.
- Verifies PIN against `OwnerRemoteRepository.verifyOwnerPin`.
- Handles rate-limiting and displays visual error feedback upon incorrect PIN.

---

## 7. Testing & Verification Plan

1. **Domain & Sensitivity Tests** (`test/features/owner/owner_domain_test.dart`):
   - Unit tests for `OwnerPulseMetrics`, `DecisionItem`, sensitivity rules.
2. **Repository & Outbox Enqueue Tests** (`test/features/owner/owner_repository_test.dart`):
   - Metric aggregation over multiple branches.
   - Atomic approval/rejection updates.
   - Outbox event generation in `sync_outbox`.
   - PIN verification and rate-limiting.
3. **State Management Tests** (`test/features/owner/owner_cubits_test.dart`):
   - `OwnerPulseCubit` state transitions and branch filtering.
   - `DecisionInboxCubit` approval, rejection, and error handling.
4. **Widget Tests** (`test/features/owner/owner_widget_test.dart`):
   - `OwnerShellScreen` navigation and tab switching.
   - `OwnerPulseView` rendering merchant cards.
   - `DecisionInboxView` approving routine vs sensitive requests (PIN dialog flow).
   - `DataFreshnessBadge` and `AppModeSwitcher` interaction.
5. **Static Analysis & Full Regression**:
   - `dart analyze lib/ test/features/owner/` (0 issues).
   - `flutter test` (all 282+ tests passing 100%).
