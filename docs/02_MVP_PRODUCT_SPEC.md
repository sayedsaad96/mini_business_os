# Mini Business OS — MVP Product Specification v4.2

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. MVP Goal

إطلاق نسخة Production-minded تسمح لتاجر صغير بتشغيل محل فعلي من:
- Windows Desktop
أو
- Android Mobile

مع Owner Remote Monitoring وAdmin Control أساسي.

---

# 2. MVP Merchant Features

## Core
- Onboarding
- Merchant activation
- Branch activation
- Products
- Customers
- Suppliers
- Sales
- Purchases
- Expenses
- Payments
- Inventory
- Invoices
- Customer balances
- Supplier balances
- Returns
- Exchanges
- Basic reports
- Backup
- Audit history

## Owner
- Dashboard
- Branch selector
- Approvals
- Alerts
- Receivables
- Payables
- Inventory view
- Shift closing summaries

---

# 3. MVP Admin Features

- Admin login
- Create Merchant
- Create Branch
- Merchant Code
- Activation Code/QR
- Subscription status
- Device list
- Last seen
- App version
- Suspend/reactivate
- Remote message
- Error reports
- Support tickets
- Admin notes
- Audit log

---

# 4. Mobile Navigation

- الرئيسية
- المبيعات
- الحسابات
- المزيد

FAB:
**+ عملية**

---

# 5. Desktop Navigation

Sidebar:
- الرئيسية
- المبيعات
- المشتريات
- العملاء
- الموردون
- المنتجات
- المخزون
- المصروفات
- التقارير
- الورديات
- الإعدادات

---

# 6. Business Setup

Admin-created merchant receives:
- merchant_id
- merchant_code

Merchant setup includes:
- display name
- logo
- owner data
- business preset
- currency
- branch
- stock enabled
- credit enabled

---

# 7. Branch Model

Each branch has:
- branch_id
- branch_code
- merchant_id
- name
- address
- phone
- manager optional
- status

---

# 8. Sales Flow

1. Select customer or cash sale
2. Add products
3. Select quantity/unit
4. Apply/edit price
5. Add discount
6. Validate permission/approval rules
7. Choose payment methods
8. Save sale
9. Generate invoice
10. Update stock and balances

---

# 9. Payment Modes

Support:
- cash
- bank transfer
- InstaPay
- wallet
- cheque
- card
- custom methods

Support:
- split payments
- partial payment
- credit

---

# 10. Purchase Flow

1. Select supplier
2. Enter supplier invoice number
3. Enter invoice date
4. Add products
5. Enter units/quantities
6. Enter purchase prices
7. Enter payment terms
8. Save
9. Increase stock
10. Update supplier payable

---

# 11. Payment Terms

Support:
- immediate
- net 7
- net 30
- net 60
- weekly payments
- monthly payments
- custom installments
- open credit

---

# 12. Inventory

Every stock change must create StockMovement.

Types:
- opening
- purchase
- sale
- return
- exchange
- damage
- loss
- adjustment
- transfer later

---

# 13. Pricing

Product stores:
- default selling price
- purchase cost reference
- minimum allowed price optional

Sale allows:
- manual price change
- discount
- customer last price
- customer special price later

---

# 14. Returns

Support:
- full return
- partial return
- no-receipt return with approval
- refund to money account
- customer credit
- reduce customer balance

---

# 15. Exchange

User can:
- return item
- add replacement item
- settle difference

Internally:
- return transaction
- new sale
- linked by exchange_id

---

# 16. Invoice Correction

Draft:
- editable

Posted:
- no destructive edit
- correction/revision
- difference applied to stock and financials
- audit record retained

---

# 17. Shifts

Cashier can:
- open shift
- enter opening cash
- perform sales
- record cash expenses
- close shift
- enter actual cash

System calculates:
- expected cash
- actual cash
- variance

---

# 18. Owner Approval

Owner can approve from mobile.

Approval methods:
- remote mobile approval
- local owner PIN
- manager approval

---

# 19. Owner Branch Dashboard

Owner can select:
- All Branches
- Branch 01
- Branch 02
- Branch 03

Shows:
- sales
- expenses
- collections
- payables
- receivables
- low stock
- approvals
- recent activity

---

# 20. Restricted Subscription Mode

Allowed:
- open app
- view data
- reports
- export
- backup

Blocked:
- new sale
- new purchase
- new expense
- new posted financial transaction

---

# 21. MVP Success Criteria

Merchant can:
- activate
- add product
- sell
- buy
- collect
- pay supplier
- track stock
- track debt
- return/exchange
- close shift
- print/share invoice

Owner can:
- monitor remotely
- approve exception
- view all branches

Admin can:
- manage merchant
- manage branch
- manage subscription
- see device/error/support state

---
# 22. V4 Operational Session Rule

For V1:

- One Operational Device is active per branch.
- One staff Operational Session is active on that device at a time.
- Staff switch using logout/lock + PIN.
- Manager Override does not create a second parallel shift.
- Owner Remote devices remain read-mostly plus approvals.

---

# 23. Employee Access MVP

Operational employee record contains:
- employee_id
- name
- role
- PIN credential
- branch assignments
- permission profile
- active/inactive status

Cashiers do not require remote cloud login by default.

---

# 24. Payment Integration Boundary

MVP payment methods are manually recorded.

The app does not:
- verify InstaPay transfers automatically
- connect directly to wallets
- connect directly to bank accounts
- initiate card acquiring

Optional reference number/proof note may be recorded.

---

# 25. Basic Tax MVP

Merchant can configure:
- taxes enabled
- default tax rate
- tax inclusive/exclusive prices

Products may be:
- taxable
- exempt

Direct ETA electronic submission is not MVP.

---

# 26. Backup MVP

User can:
- create local backup
- validate backup metadata
- restore after explicit confirmation

Before restore:
- create safety snapshot where possible

---

# 27. Reports MVP Baseline

Must include:
- sales
- expenses
- estimated gross profit
- receivables
- payables
- inventory
- money account movement
- shift closing

Common filters:
- date
- branch
- employee

---
# 28. Solo Operator

A merchant may operate without a separate Cashier/Manager hierarchy.

If the active operational identity is Owner:
- Owner permissions apply directly
- no self-approval request is generated
- offline Owner actions are allowed according to Owner permissions
- audit logging still applies

---

# 29. Employee Revocation During Offline Session

When connectivity returns:
1. sync service refreshes authorization/revocation state as a priority
2. if active employee is disabled, prevent new transactions
3. lock/end the session
4. preserve already-created local transactions
5. flag transactions whose local creation time is after server `disabled_at` for Owner review

---

# 30. Backup Export Destination

MVP backup export:
- Windows → Save As / chosen folder
- Android → file picker or share sheet
- iOS → Files/share sheet

No native third-party cloud-drive integration is required.

---
# 31. MVP Differentiation Features

These are **Core MVP priorities**, not optional polish.

## 31.1 Owner Pulse

Owner Home must surface:

- مبيعات اليوم
- المقبوض اليوم
- ليا عند العملاء
- عليا للموردين
- محتاج انتباهك

## 31.2 Decision Inbox

A dedicated Owner surface for:
- approvals
- exceptions
- anomalies
- overdue items
- branch issues

## 31.3 Quick Business Actions

The default merchant experience must expose:

- بعت
- اشتريت
- قبضت
- دفعت
- صرفت

These actions map internally to richer accounting/business models.

## 31.4 Credit & Collections

Customer and supplier balances must be accessible directly from:
- Home
- Customer profile
- Supplier profile
- Quick actions

## 31.5 Last Customer Price

When practical in MVP, sale flow should show:
- default product price
- customer's most recent selling price

so the merchant can make a fast informed pricing decision.

## 31.6 Business Preset Defaults

Preset should preconfigure relevant defaults such as:
- common units
- credit enabled/disabled
- stock behavior
- common sale mode
- useful shortcuts

without hard-coding the vertical into the commerce core.

## 31.7 Data Freshness

Owner remote views must show:
- last successful sync
- freshness state when applicable

---

# 32. Simplicity Acceptance Criteria

The MVP is not acceptable if common operations require unnecessary ERP-style complexity.

Required:

- First sale target: under 3 minutes from activation/setup path.
- Common sale requires only essential fields.
- Common collection can be recorded without opening a complex accounting screen.
- Common supplier payment can be recorded directly.
- Home answers business questions directly.
- Advanced settings do not dominate first-time experience.
- Arabic default copy uses merchant-friendly language.
- Empty states tell the user the next useful action.
- Common error messages explain what to do next.
