# Phase 8: Roles, Staff Permissions & Approval Engine Design Specification

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview & Business Objectives
In small to mid-sized retail and merchant setups, point-of-sale terminals and back-office workstations are frequently shared among multiple team members across different shifts. A rigid authentication system causes bottlenecks, while an unmonitored system causes shrinkage, unauthorized discounts, and cash leakage.

Phase 8 introduces a **lightweight, enterprise-grade, policy-driven security and approval engine**:
1. **Role-Based Hierarchy**: 5 standard roles (`owner`, `manager`, `cashier`, `accountant`, `viewer`).
2. **Fast Operational Staff Switching**: Persistent branch session with seamless 4-digit PIN lock/switch flow on shared operational devices.
3. **Limit-Based Quantitative Policies**: Granular, role-level numeric thresholds (max discount %, max refund amount, max expense amount, max shift variance) configured by the merchant.
4. **Instant In-Place Manager Overrides**: Frictionless PIN-based approval dialog (`ManagerOverrideDialog`) appearing directly where an exception occurs (POS discount, invoice cancellation, large refund, cash shift deficit).
5. **Solo Operator / Owner-as-Cashier Rule**: When the active operational user is the Owner, approval thresholds are bypassed; integrity, tenant/branch, session, entitlement and audit checks still apply without self-approval friction.
6. **Immutable Approval Audit Trail**: Every exception or override records full forensic provenance (who requested, who approved, method, timestamp, requested value, policy threshold, and reason).

---

## 2. Architecture & Layering

Following the project's Clean Architecture standards:

```
lib/features/auth/
├── data/
│   ├── models/                  # Drift data mappings & converters
│   └── repositories/
│       ├── staff_repository_impl.dart     # Staff management & PIN hashing
│       ├── policy_repository_impl.dart    # Role limit policies & defaults
│       └── approval_repository_impl.dart  # Audit log recording & querying
├── domain/
│   ├── models/
│   │   ├── user_profile.dart              # User profile entity & UserRole
│   │   ├── user_role.dart                 # Enum & localized titles/badges
│   │   ├── policy_limit.dart              # Policy thresholds per role
│   │   ├── approval_action.dart           # Action, value & target entity
│   │   ├── approval_evaluation.dart       # Evaluation result: Allowed / Required / Blocked
│   │   └── approval_log_entry.dart        # Audit log entity
│   ├── repositories/
│   │   ├── staff_repository.dart
│   │   ├── policy_repository.dart
│   │   └── approval_repository.dart
│   └── services/
│       ├── approval_service.dart          # Interceptor logic & rule evaluation
│       └── staff_auth_service.dart        # Active staff session & PIN validation
└── presentation/
    ├── cubit/
    │   ├── staff_auth_cubit.dart          # Active staff state & lock status
    │   ├── staff_management_cubit.dart    # CRUD staff list & editing
    │   ├── policy_settings_cubit.dart     # Policy limits configuration
    │   └── approval_audit_cubit.dart      # Audit logs list & filter
    ├── dialogs/
    │   ├── staff_switch_dialog.dart       # 4-digit PIN keypad & user switcher
    │   └── manager_override_dialog.dart   # On-the-spot manager approval popup
    ├── screens/
    │   ├── staff_management_screen.dart   # Team members list & add/edit form
    │   ├── policy_settings_screen.dart    # Limits & emergency cap settings
    │   └── approval_audit_screen.dart     # Audit trail history screen
    └── widgets/
        └── active_staff_badge.dart        # Top bar active user chip & quick lock
```

---

## 3. Database Schema (Drift SQLite)

### 3.1 `Users` Table Enhancement
Existing `UsersTable` updated with optional `branch_id`:
- `id`: Text (UUID, Primary Key)
- `merchant_id`: Text
- `EmployeeBranchMembership`: explicit (employee_id, branch_id, permission_profile_id), supporting any subset; null never grants access
- `name`: Text
- `role`: Text (`owner`, `manager`, `cashier`, `accountant`, `viewer`)
- `pin_credential`: adaptive KDF hash (Argon2id or platform-supported equivalent), per-user salt and keystore-protected secret; persistent throttling/lockout
- `is_active`: Bool (default true)
- `created_at`: DateTime

### 3.2 `PolicyLimitsTable`
Stores role-based numeric thresholds:
- `id`: Text (Primary Key)
- `merchant_id`: Text
- `role`: Text (`cashier`, `manager`)
- `max_discount_percent`: Int (e.g. 5 for 5%, 10 for 10%)
- `max_refund_amount_cents`: Int (e.g. 50000 = 500.00 EGP, 300000 = 3000.00 EGP)
- `max_expense_amount_cents`: Int (e.g. 30000 = 300.00 EGP, 200000 = 2000.00 EGP)
- `max_shift_variance_cents`: Int (e.g. 10000 = 100.00 EGP, 50000 = 500.00 EGP)
- `emergency_manager_cap_percent`: Int (e.g. 12 for 12%)
- `can_edit_price`: Bool (default false for cashier)
- `can_cancel_invoice`: Bool (default false for cashier, true for manager)
- `updated_at`: DateTime

### 3.3 `ApprovalRequestsTable`
Immutable audit log of all approval requests and overrides:
- `id`: Text (Primary Key)
- `merchant_id`: Text
- `branch_id`: Text
- `requested_by_user_id`: Text
- `approved_by_user_id`: Text (Nullable)
- `action_type`: Text (`discount`, `belowMinPrice`, `refund`, `cancellation`, `expense`, `shiftVariance`, `priceOverride`)
- `target_entity_id`: Text
- `target_entity_description`: Text
- `requested_value`: Text
- `policy_limit`: Text
- `status`: Text (`approvedLocally`, `emergencyOverride`, `rejected`, `pending`)
- `reason`: Text (Nullable)
- `created_at`: DateTime
- `resolved_at`: DateTime (Nullable)

---

## 4. Business Logic & Interceptor Engine

### 4.1 Evaluation Matrix
| Action Type | Cashier Policy Default | Manager Policy Default | Owner |
|---|---|---|---|
| **Manual Discount** | Up to 5% | Up to 10% | Unlimited |
| **Emergency Cap** | N/A | Up to 12% (Logged) | Unlimited |
| **Sale Return Refund** | Up to 500.00 EGP | Up to 3,000.00 EGP | Unlimited |
| **Cash Expense** | Up to 300.00 EGP | Up to 2,000.00 EGP | Unlimited |
| **Shift Variance Deficit** | Up to 100.00 EGP | Up to 500.00 EGP | Unlimited |
| **Invoice Cancellation (Void)** | Requires Approval | Allowed | Allowed |
| **Below Min Selling Price** | Requires Approval | Requires Approval | Allowed |

### 4.2 Interceptor Workflow
```dart
Future<ApprovalEvaluationResult> evaluate({
  required UserProfile activeUser,
  required ApprovalAction action,
})
```
1. Validate actor membership, active session/device/entitlement and action integrity in the posting use-case. Owner may then bypass approval thresholds only.
2. Fetch merchant `PolicyLimit` for `activeUser.role`.
3. Compare `action.value` against `policyLimit`:
   - If within threshold: return `ApprovalEvaluationResult.allowed()`.
   - If exceeds cashier limit but within manager limit: return `ApprovalEvaluationResult.required(requiredRole: UserRole.manager, ...)`.
   - If exceeds manager limit: return `ApprovalEvaluationResult.required(requiredRole: UserRole.owner, ...)`.
   - If emergency cap enabled and within cap: flag as `isEmergencyAllowed`.

### 4.3 Dialog Trigger & Execution
When `required` is returned, caller displays `ManagerOverrideDialog`:
- Cashier enters Manager/Owner PIN + reason.
- `StaffAuthService.verifyOverridePin(pin, requiredRole)` verifies:
  1. PIN matches an active employee.
  2. Employee has the explicit approving permission and action limit in this branch; roles have no implicit total ordering.
- On success:
  - Appends record to `ApprovalRequestsTable` with status `approvedLocally` (or `emergencyOverride`).
  - Returns `true` to the calling action to proceed.
- On failure/dismiss: returns `false`, aborting the unauthorized action.

---

## 5. UI / UX Specifications (Arabic RTL)

1. **`ActiveStaffBadge`**:
   - Placed in top AppBars.
   - Shows avatar circle + employee first name + role tag (e.g. `أحمد (كاشير)`).
   - Tap triggers `StaffSwitchDialog`.
2. **`StaffSwitchDialog`**:
   - Clean Arabic modal.
   - List of branch staff with role indicators.
   - 4-digit PIN pad with tactile buttons and masked input dots (`• • • •`).
3. **`ManagerOverrideDialog`**:
   - Header with warning icon and title "موافقة واعتماد المدير".
   - Details of the requested exception and policy ceiling in contrasting chips.
   - Numeric PIN keypad for the approving manager.
   - Reason input field (e.g. "موافقة شفهية من العميل المميز").
4. **`StaffManagementScreen` & `PolicySettingsScreen`**:
   - Clean, standard list views and forms aligned with existing app theme (`AppTheme.slatePrimary`, `AppTheme.emeraldAction`).

---

## 6. Verification & Testing Plan
- **Unit Tests**:
  - `PolicyLimit` defaults and serialization.
  - `ApprovalService` evaluation rules across roles, limits, and solo operator bypass.
  - PIN hashing and verification logic.
- **Database Tests**:
  - `UsersTable` schema migration / branch assignment.
  - `PolicyLimitsTable` CRUD operations.
  - `ApprovalRequestsTable` insertion and query filtering.
- **Repository & Service Tests**:
  - `StaffRepositoryImpl` and `ApprovalRepositoryImpl` atomic recording.
- **Screen & Dialog Widget Tests**:
  - `StaffSwitchDialog` rendering and PIN authentication.
  - `ManagerOverrideDialog` handling approved and rejected paths.
  - `ActiveStaffBadge` integration.
- **Overall System Verification**:
  - Full suite `flutter test` must pass (100%).
  - `flutter analyze` must report 0 issues.

---

## V4.3 Enforcement and Remote Approval Requirements

Add employee policy overrides, policy version, per-action emergency caps, explicit branch memberships and immutable request/decision events. The posting use-case validates payload hash, actor, scope, expiry, policy version and unused approval, consuming approval in the same transaction as posting/outbox. UI-only checks are insufficient. Remote decision uses server compare-and-set and pending/approved/rejected/expired/cancelled/consumed lifecycle. Changes after approval require reevaluation; Owner remote never posts operational documents. PIN retry state persists across restarts.
