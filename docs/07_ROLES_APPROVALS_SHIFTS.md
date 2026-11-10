# Mini Business OS — Roles, Approvals & Shifts

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Roles

Default:
- Owner
- Manager
- Cashier
- Accountant
- Viewer

---

# 2. Permission Examples

- create sale
- edit price
- discount
- return
- exchange
- cancel invoice
- edit posted invoice
- stock adjustment
- expense
- supplier payment
- view profit
- view reports
- close shift

---

# 3. Limit-Based Permissions

Example:

## Cashier
- discount up to 5%
- refund up to 500
- expense up to 300
- no old invoice edit

## Manager
- discount up to 10%
- refund up to 3,000
- expense up to 2,000

## Owner
- unlimited by default

---

# 4. Approval Engine

Request fields:
- request_id
- merchant_id
- branch_id
- employee_id
- type
- target
- requested_value
- allowed_limit
- reason
- created_at
- status

---

# 5. Approval Types

- discount
- low price
- refund
- exchange
- cancellation
- invoice correction
- stock adjustment
- expense
- shift variance

---

# 6. Approval Methods

## Remote Owner
Push notification → approve/reject.

## Local Owner
Approval PIN.

## Manager
Within manager limit.

---

# 7. Management by Exception

No notification for normal operations.

Notify only when policy exceeded.

---

# 8. Offline & Emergency Approval

## Normal Rule

If action is within Cashier limit:
- proceed

If above Cashier but within Manager limit:
- Manager PIN can approve locally, including offline

If above Manager limit:
- request Owner Remote approval when online

## Optional Emergency Override

Merchant may enable a specific Emergency Manager Cap.

Example:
- Cashier: up to 5%
- Manager: up to 10%
- Emergency Manager Cap: up to 12%
- Above 12%: Owner required

Emergency override must:
- require Manager PIN
- require reason
- be flagged as emergency
- sync to Owner
- generate notification after connectivity returns
- appear in audit reports

No unlimited offline bypass.

# 9. Shift Model

Shift:
- shift_id
- branch_id
- user_id
- device_id
- opened_at
- opening_cash
- closed_at
- expected_cash
- actual_cash
- variance
- status

---

# 10. Shift Opening

Cashier:
- login
- open shift
- enter opening cash

---

# 11. Shift Closing

System calculates:
- opening cash
- cash sales
- cash collections
- cash refunds
- cash expenses
- bank deposits/transfers
- expected cash

Cashier enters:
- actual cash

System calculates:
- variance

---

# 12. Variance Rule

Example:
- <= 100 → close
- 100–500 → manager review
- > 500 → owner approval

---

# 13. Audit

Every approval records:
- who requested
- who approved
- method
- timestamp
- device
- reason

---
# 14. Shared Operational Device Rule

V1 supports multiple staff profiles per branch, but:
- only one active operational staff session per device
- only one active cashier shift per operational lane/device
- switching staff requires explicit lock/switch flow
- a Manager Override does not silently change transaction ownership

Transaction ownership remains the employee who created the transaction, while approval ownership remains the manager/owner who approved it.

---
# 15. Solo Operator / Owner-as-Cashier

A small merchant may have no Manager role.

When Owner is the active operational user:
- Cashier and Manager limits do not downgrade the Owner
- Owner-level permission is evaluated locally
- the system never requests Owner approval from the same Owner
- Owner may operate offline
- configured re-authentication can still be required for sensitive actions

---

# V4.3 Enforcement, Sessions and Cash

Apply contract §7–8. Enforce permissions at every posting use-case. Approval binds exact payload, actor, target revision, policy version, expiry and one-time consumption. Owner bypass concerns approval thresholds only. Each drawer movement carries shift_id; refunds and checkout purchase payments are included. Staff switch requires reconciliation/closure of the prior shift; close_pending_approval freezes drawer writes until approval or capped emergency handling. Evaluate absolute variance for both shortage and surplus.
