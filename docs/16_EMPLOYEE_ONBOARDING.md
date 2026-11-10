# Mini Business OS — Employee Onboarding

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Employee Types

## Local Operational Staff
Typical:
- Cashier
- Store worker
- Local accountant

Authentication:
- Employee Profile + PIN

## Cloud User
Typical:
- Owner
- Remote Manager

Authentication:
- cloud account
- secure session
- optional biometrics at device level

---

# 2. Add Employee Flow

Owner/Manager:
1. Employees
2. Add Employee
3. Enter name
4. Select role
5. Select branch(es)
6. Apply permission preset
7. Customize limits optional
8. Create temporary PIN
9. Employee changes PIN on first use if policy enabled

---

# 3. PIN Security

PIN must:
- never be stored plaintext
- be securely hashed/verified
- have retry throttling
- lock temporarily after repeated failures

Admin SaaS must never display the PIN.

---

# 4. Default Role Presets

## Cashier
- sale
- collection
- invoice print
- limited discount

## Manager
- cashier permissions
- local approvals within manager limit
- returns
- shift review

## Accountant
- financial views
- suppliers
- expenses
- reports according to permission

## Viewer
- read only

## Owner
- full merchant control
- remote approvals
- branch dashboards

---

# 5. Shared Device Login

Operational device has:
- branch activation
- employee lock screen

Employee enters PIN.

Only one employee session is active at a time.

---

# 6. Switch Employee

Flow:
1. lock current session
2. preserve/close shift according to policy
3. next employee enters PIN
4. new actions are attributed to new employee

---

# 7. Disable Employee

Disabling an employee:
- blocks future login
- keeps historical transactions
- keeps audit attribution

Never delete employee history that is referenced by posted transactions.

---

# 8. Remote Manager Upgrade

If a Manager needs remote access:
- create/link cloud identity
- require stronger authentication
- preserve same employee/user identity mapping

This is optional and not required for every manager in MVP.

---
# 9. Disable Employee During Offline Session

Remote disable semantics:

- `disabled_at` is recorded in cloud.
- An offline device may continue temporarily because it has not received the revocation.
- On reconnect, employee status refresh has priority.
- If the current employee is disabled, the session is immediately locked before new transactions.
- Existing local transactions are preserved.
- Transactions created after `disabled_at` but before the revocation reached the device are flagged for Owner review.

Disabling an employee never erases historical transaction attribution.

---

# V4.3 Staff Security Contract

Use explicit EmployeeBranchMembership rows for selected branches. Store PIN verification with adaptive KDF, unique salt, protected device secret and persistent retry throttling; PINs are neither cloud logins nor activation codes. Add role defaults plus per-employee overrides. Staff switch reconciles/closes the prior shift; manager override preserves cashier ownership. Cloud identity mapping and remote employee/policy control are explicit, versioned control-plane operations. See contract §7–8.
