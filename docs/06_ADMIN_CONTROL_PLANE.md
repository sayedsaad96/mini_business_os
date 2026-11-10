# Mini Business OS — Admin Control Plane v4.1

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Purpose

Admin Dashboard هو CRM + Operations Center لكل التجار الذين يستخدمون المنتج.

---

# 2. Admin Goals

Admin can:
- find merchant
- view branches
- view subscription
- view devices
- see app version
- see last activity
- send messages
- suspend/reactivate
- review errors
- manage tickets
- audit actions

---

# 3. Merchant Record

Fields:
- merchant_id
- merchant_code
- business_name
- owner_name
- phone
- email
- main_address
- business_preset
- plan
- status
- created_at

---

# 4. Branch Record

Fields:
- branch_id
- branch_code
- merchant_id
- name
- address
- phone
- manager
- operational_mode
- status

---

# 5. Merchant Code

Example:
`MER-00142`

Branch:
`MER-00142-B01`

---

# 6. Merchant Dashboard

Shows:
- plan
- status
- branch count
- device count
- active users
- last seen
- app version
- open errors
- support tickets
- renewal date

---

# 7. Branch Dashboard

Shows:
- branch name
- code
- address
- operational device
- manager
- last sync
- app version
- active shift

---

# 8. Subscription Actions

- start trial
- extend trial
- activate
- change plan
- grace
- restrict
- suspend
- reactivate
- cancel

Sensitive actions require reason.

---

# 9. Device Management

Admin can:
- view
- rename
- revoke cloud access
- replace
- assign branch

No arbitrary remote control.

---

# 10. Remote Messages

Types:
- info
- billing
- warning
- maintenance
- support

Targets:
- merchant
- branch
- cohort
- all

---

# 11. Errors

Fields:
- error_id
- merchant
- branch
- device
- app_version
- platform
- screen
- sanitized stack
- severity
- count
- status

---

# 12. Support

Ticket:
- merchant
- branch
- user
- description
- attachment optional
- error reference
- status
- assigned admin
- notes

---

# 13. Feature Flags

Scopes:
- global
- plan
- business preset
- merchant
- branch

---

# 14. Admin Roles

- super_admin
- billing_admin
- support_admin
- operations_admin
- read_only_admin

---

# 15. Audit Log

Sensitive actions:
- subscription changes
- suspend/reactivate
- device revoke
- feature override
- support access
- admin role change

Append-only.

---

# 16. Admin Privacy Boundary

Default admin access:
- metadata
- subscription
- devices
- diagnostics

Business data inspection should be scoped, limited, and auditable.

---

# 17. Admin KPI

- total merchants
- active
- trial
- past due
- restricted
- suspended
- active branches
- active devices
- crash-free merchants
- open tickets
- old app versions

---
# 18. Activation Management

Admin can generate activation for:
- Operational Device
- Owner Pairing
- Replacement Device

Activation record includes:
- activation_id
- merchant_id
- branch_id
- type
- expires_at
- used_at
- attempt_count
- status

Admin can revoke unused activation codes.

---

# 19. Employee Visibility

Admin SaaS dashboard may show operational metadata such as:
- number of employees
- active roles
- last branch activity

It should not expose employee PIN credentials.

---

# 20. Owner Platform

Merchant profile should record Owner device platforms:
- Android
- iOS

---

# V4.3 Provisioning and Replacement

Production activation uses canonical server IDs, atomic single-use redemption, device-bound retry and signed entitlement. Device reassignment is not a mutable branch_id edit on historical data. Planned/disaster replacement follows writer epoch retirement and recovery quarantine in contract §9. Business-data support inspection requires time-limited, scoped, audited access. Admin cannot expose employee PIN credentials or silently bypass writer/tenant rules.
