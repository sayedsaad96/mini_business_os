# Mini Business OS — Payments, Receivables & Payables

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Money Accounts

Examples:
- Cash Drawer
- NBE Bank
- CIB Bank
- Vodafone Cash
- InstaPay
- Wallet
- Cheques Pending
- Custom

---

# 2. Payment Method vs Money Account

Example:

Payment Method:
InstaPay

Destination Money Account:
NBE Bank

---

# 3. Split Payment

Invoice 10,000:

- Cash 3,000
- Wallet 2,000
- InstaPay 1,000
- Due 4,000

---

# 4. Internal Transfer

Cash to bank deposit:
- Cash -20,000
- Bank +20,000

Not expense.
Not revenue.

---

# 5. Cheques

Cheque fields:
- cheque number
- bank
- due date
- amount
- status

Statuses:
- pending
- cleared
- bounced
- cancelled

---

# 6. Supplier Payables

Purchase invoice:
- total
- paid
- remaining
- due date
- schedule

---

# 7. Customer Receivables

Sale invoice:
- total
- paid
- remaining
- due date
- schedule

---

# 8. Payment Schedules

Types:
- weekly
- monthly
- net 30
- net 60
- custom
- open credit

---

# 9. Payment Allocation

Payment can be allocated:
- automatic oldest first
- manual across invoices

---

# 10. Supplier Profile

Show:
- total purchases
- paid
- outstanding
- overdue
- due this week
- invoice list
- payment schedule

---

# 11. Customer Profile

Show:
- total sales
- paid
- outstanding
- overdue
- due this week
- invoice list
- collection schedule

---

# 12. Aging

User-friendly buckets:
- due today
- 1–7 days late
- 8–30
- 30+

---

# 13. Owner Cash Forecast

Later:
- expected collections
- supplier payments
- expected expenses
- expected net cash

---

# 14. Reminder System

Examples:
- supplier payment tomorrow
- customer collection due
- overdue invoice

---
# 15. MVP Digital Payment Boundary

In V1/MVP, these are manual bookkeeping payment methods:

- InstaPay
- Vodafone Cash
- Other wallets
- Bank transfer
- Card/manual terminal record

The user records that payment occurred.

The system does not automatically:
- confirm transfer settlement
- query bank balance
- access wallet balance
- initiate transfer
- reconcile bank statements

Optional fields:
- transaction reference
- sender/account note
- proof attachment later

Live integrations belong to future roadmap.

---

# V4.3 Ledger and Settlement Rules

The event/sign table and payment/allocation/schedule schema in contract §3–4 are mandatory. Record full invoices and separate payments; current balances are rebuildable. Payment is not restricted to a single sale_id/purchase_id. Allocations may span invoices of the same party/branch/currency, with excess as explicit credit. Pending cheques never count as spendable bank money or settled debt. Clearing/bounce/reversal creates auditable transitions. MoneyAccountMovement is the authoritative account ledger; internal transfers are paired and excluded from revenue/expense. Cross-branch shared mutable money balances are outside V1.
