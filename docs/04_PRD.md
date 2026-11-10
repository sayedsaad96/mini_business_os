# Mini Business OS — PRD v4.2

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Product Scope

Cross-platform merchant management system with:

## Merchant Operational
- Android
- Windows

## Owner Control
- Android
- iOS

## Platform Administration
- Web Admin

---

# 2. Tenant Model

Top-level:
- Merchant / Organization

Nested:
- Branch
- User
- Device
- Shift
- Transaction

---

# 3. Functional Requirements

## FR-001 Merchant Provisioning
Admin creates merchant.

## FR-002 Branch Provisioning
Admin creates branch.

## FR-003 Device Activation
Operational device requires one-time activation.

## FR-004 User Membership
Users belong to merchant and one or more branches.

## FR-005 Role Assignment
Roles determine permissions and limits.

## FR-006 Sales
Cash/partial/credit/split payment.

## FR-007 Purchases
Supplier invoice + payment terms.

## FR-008 Inventory Ledger
Every stock mutation creates movement.

## FR-009 Pricing
Editable price + discount + minimum price rules.

## FR-010 Receivables
Track customer outstanding.

## FR-011 Payables
Track supplier outstanding.

## FR-012 Installments
Payment schedules.

## FR-013 Money Accounts
Cash/bank/wallet/cheque/custom.

## FR-014 Transfers
Move money between internal accounts.

## FR-015 Returns
Full/partial return.

## FR-016 Exchange
Return + replacement sale.

## FR-017 Correction
Revision without destructive history.

## FR-018 Stock Count
Physical count and adjustments.

## FR-019 Damage/Loss
Recorded as stock movement.

## FR-020 Shifts
Open/close with variance.

## FR-021 Approvals
Rule-driven approvals.

## FR-022 Owner Remote
Read dashboards + approve/reject.

## FR-023 Multi-Branch
Owner sees consolidated and per-branch data.

## FR-024 Admin Control
Admin manages merchants/subscriptions/devices.

---

# 4. Data Entities

- Merchant
- Branch
- MerchantUser
- Role
- Permission
- Device
- Shift
- Product
- Unit
- ProductUnit
- PriceHistory
- Customer
- Supplier
- Sale
- SaleItem
- Purchase
- PurchaseItem
- InvoiceRevision
- Payment
- PaymentAllocation
- PaymentSchedule
- MoneyAccount
- MoneyTransfer
- Expense
- StockMovement
- StockCount
- Return
- ReturnItem
- Exchange
- ApprovalRequest
- ApprovalAction
- Subscription
- Entitlement
- SupportTicket
- ErrorReport
- AuditLog

---

# 5. Core Business Rules

## BR-001
No posted invoice hard delete.

## BR-002
Posted invoice edit creates correction/revision.

## BR-003
All inventory changes generate StockMovement.

## BR-004
All money movements target MoneyAccount.

## BR-005
Split payments allowed.

## BR-006
Customer balance derives from transactions.

## BR-007
Supplier balance derives from transactions.

## BR-008
Price change does not alter historical invoices.

## BR-009
Approval required when policy threshold exceeded.

## BR-010
Subscription suspension does not delete data.

---

# 6. Non-Functional Requirements

## Offline
Operational sales must work offline.

## Performance
Local screens should be responsive.

## Integrity
Critical writes atomic.

## Security
Tenant isolation mandatory.

## Auditability
Sensitive changes traceable.

## Localization
Arabic RTL first, English LTR supported.

## Responsive
Mobile + desktop adaptive.

---

# 7. Analytics Events

- merchant_activated
- branch_activated
- product_created
- sale_completed
- sale_price_changed
- discount_applied
- approval_requested
- approval_approved
- approval_rejected
- purchase_completed
- payment_recorded
- installment_created
- return_created
- exchange_created
- invoice_corrected
- stock_adjustment_created
- stock_count_completed
- shift_opened
- shift_closed
- shift_variance_detected
- owner_dashboard_viewed
- admin_merchant_suspended

---

# 8. Acceptance Criteria

Release when:
- offline sale works
- stock is consistent
- split payment works
- installment schedules work
- customer/supplier balances reconcile
- returns/exchanges reconcile
- correction preserves audit trail
- shift close reconciles
- owner approval works
- branch separation works
- tenant isolation verified

---
# 9. V4 Additional Functional Requirements

## FR-025 Operational Session
A branch operational device shall allow one active staff session at a time.

## FR-026 Local Staff PIN
Operational staff shall authenticate locally using a securely stored/verifiable PIN credential.

## FR-027 Emergency Approval Policy
A merchant may configure an emergency manager approval cap.
Any emergency override shall be audited and surfaced to the Owner after sync.

## FR-028 Manual Digital Payment Recording
Digital payment methods in MVP shall be manual records only.

## FR-029 Basic Tax Calculation
The system shall support optional configurable tax calculation.

## FR-030 Owner iOS
Owner Control shall support iOS in addition to Android.

## FR-031 Backup Validation
Restore shall validate:
- merchant identity
- schema version
- backup version
- integrity metadata

## FR-032 Activation Security
Activation credentials shall:
- expire
- be one-time
- be rate limited
- be scoped to merchant/branch/type

---

# 10. Deferred Requirements

Explicitly deferred:
- live bank APIs
- live InstaPay verification
- wallet APIs
- payment acquiring
- ETA e-Invoice submission
- ETA e-Receipt submission
- concurrent offline operational devices in the same branch

---
# 11. V4.1 Additional Requirements

## FR-033 Owner Master-Data Boundary
Owner Control shall not directly edit product master data, default prices, inventory quantities, or posted transactions in V1.

## FR-034 Solo Operator
An active Owner operating the branch shall use Owner-level permissions locally without self-approval.

## FR-035 Employee Revocation Refresh
When connectivity returns, authorization/revocation refresh shall occur before permitting further operational actions.

## FR-036 Revocation Audit Window
Offline transactions created after the server-side employee `disabled_at` but before revocation reaches the device shall be retained and flagged for Owner audit.

## FR-037 Backup Destination
Backup export shall use OS-native file save/share capabilities. Third-party drive API integration is deferred.

---
# 12. V4.2 Product Differentiation Requirements

## FR-038 Owner Pulse
Owner Home shall show direct business answers for:
- sales today
- collections today
- customer receivables
- supplier payables
- items needing attention

## FR-039 Decision Inbox
Owner Control shall provide a unified exception/decision surface for approvals and important operational anomalies.

## FR-040 Quick Business Actions
Merchant UI shall provide direct access to:
- Sale
- Purchase
- Collection
- Supplier Payment
- Expense

with merchant-friendly labels in Arabic.

## FR-041 Progressive Disclosure
Common transaction screens shall show essential fields first and hide advanced fields/options unless needed.

## FR-042 Business Preset Defaults
Business Preset shall configure useful defaults without changing the generic commerce domain model.

## FR-043 Commercial Memory
Customer-facing workflows shall be able to surface historical commercial context such as recent/last selling price and payment history where available.

## FR-044 Data Freshness
Remote Owner data shall expose last-sync/freshness state when the data may not be current.

## FR-045 Credit Visibility
Receivables and payables shall be first-class navigation/home data, not only reports.

## FR-046 Merchant-Friendly Language
Default Arabic UI shall prefer operational terms over accounting terminology.

---

# 13. V4.2 Product Experience Business Rules

## BR-011
A complex internal accounting/data model must not automatically create a complex user workflow.

## BR-012
Owner Pulse prioritizes actionable numbers over decorative analytics.

## BR-013
Decision Inbox prioritizes exceptions over routine events.

## BR-014
A user should not need to know the accounting module behind a common action.

## BR-015
Advanced settings are progressively disclosed.

## BR-016
Business Presets configure defaults; they do not fork the core business model.

---

# 14. Simplicity Release Acceptance

Before MVP release validate:

- new merchant can reach first sale in the target onboarding flow without navigating advanced settings
- common cash sale is fast and obvious
- collection flow is reachable directly from customer context
- supplier payment is reachable directly from supplier context
- owner can understand daily business state without opening Reports
- owner can identify all pending decisions from one inbox
- remote data freshness is visible
- Arabic terminology is understandable without accounting knowledge

---

# V4.3 Integrity Requirements

FR-047 Atomic posting/outbox and atomic idempotent server ingestion (contract §10).
FR-048 Full-invoice party subledger, money movements, payment allocations/schedule revisions and cheque settlement (§3–4).
FR-049 Source-line return caps, split settlement, immutable invoice revisions and guarded cancellation (§5).
FR-050 Precise inventory carrying value, rational conversion, no negative tracked stock and count freeze (§2, §7).
FR-051 Branch-owned master data and balances; explicit employee branch memberships (§8–9).
FR-052 Payload-bound, expiring, single-use approvals enforced in posting use-cases (§8).
FR-053 Writer epoch handover, quarantine and recovery intake (§9–10).
FR-054 Encrypted consistent backup and online cloud reconciliation before restored writes (§11).
FR-055 Line tax/discount snapshots and deterministic residual allocation (§6).
FR-056 Separate posting/return/payment/receipt lifecycle dimensions (§5).

Release acceptance includes every scenario in contract §14; document or unit-test completion does not establish production readiness.
