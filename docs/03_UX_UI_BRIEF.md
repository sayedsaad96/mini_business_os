# Mini Business OS — UX/UI Brief v4.2

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Design Goal

The app must feel:
- simple
- fast
- modern
- business-focused
- not like ERP
- Arabic-native

---

# 2. Mobile UX

Touch-first:
- large actions
- bottom navigation
- FAB
- bottom sheets
- single-column forms
- fast numeric entry

---

# 3. Desktop UX

Keyboard + mouse-first:
- sidebar
- wide workspaces
- tables when useful
- keyboard shortcuts
- search autofocus
- multi-pane layout
- print workflows

---

# 4. Owner Mobile UX

Owner Home:

## All Branches
- Sales today
- Expenses
- Collections
- Receivables
- Payables

## Branch Cards
- Branch 01
- Branch 02
- Branch 03

## Needs Attention
- approval requests
- low stock
- overdue collections
- large refunds
- shift variance

---

# 5. Approval Center

Cards show:
- branch
- employee
- customer
- invoice
- requested action
- current value
- allowed limit
- reason

Actions:
- Approve
- Reject
- View details

Sensitive approval:
- biometric/PIN confirmation

---

# 6. Product UX

Product details:
- current stock
- base unit
- sale units
- purchase units
- current price
- average cost
- minimum price
- stock history
- price history

---

# 7. Sale UX

Desktop:
- customer selector
- search field
- product results
- cart
- quantity/unit
- editable price
- discount
- payment panel
- print

Mobile:
- step-based simpler flow

---

# 8. Payment UX

Allow multiple payment rows:

Example:
- Cash 3,000
- Vodafone Cash 2,000
- InstaPay 1,000
- Remaining 4,000 due

---

# 9. Supplier Payment Schedule UX

Supplier profile shows:
- total purchases
- paid
- outstanding
- due this week
- overdue

Payment timeline:
- due date
- amount
- status

---

# 10. Return UX

From invoice:
- Return
- Exchange
- Correct Invoice
- Cancel Invoice

Return screen:
- item
- quantity
- condition
- reason
- settlement method

---

# 11. Stock Count UX

Start Count:
- all
- category
- selected items

Optional:
- Blind Count

Review differences before posting.

---

# 12. Shift Closing UX

Show:
- opening cash
- cash sales
- cash collections
- cash expenses
- transfers
- expected cash
- actual cash
- variance

If variance exceeds limit:
- Approval Required

---

# 13. Admin Dashboard UX

Navigation:
- Overview
- Merchants
- Branches
- Subscriptions
- Devices
- Errors
- Support
- Messages
- Feature Flags
- Audit Logs

---

# 14. Admin Merchant Profile

Tabs:
- Overview
- Branches
- Subscription
- Devices
- Errors
- Support
- Messages
- Audit

---

# 15. Figma Required Screens

## Merchant
1. Activation
2. Business Setup
3. Home Mobile
4. Home Desktop
5. Add Transaction
6. Sales List
7. New Sale Desktop
8. New Sale Mobile
9. Payment
10. Invoice
11. Customer Profile
12. Supplier Profile
13. Payment Schedule
14. Products
15. Product Details
16. Stock History
17. Purchase
18. Expense
19. Return
20. Exchange
21. Invoice Correction
22. Stock Count
23. Shift Open
24. Shift Close
25. Reports
26. Settings

## Owner
27. Owner Dashboard
28. All Branches
29. Branch Dashboard
30. Approval Center
31. Approval Detail
32. Alerts
33. Receivables
34. Payables

## Admin
35. Admin Login
36. Overview
37. Merchant List
38. Merchant Profile
39. Branches
40. Subscription
41. Devices
42. Errors
43. Support
44. Messages
45. Audit Logs

---

# 16. Figma Prompt Seed

Design a production-grade Arabic-first cross-platform business operating system for small merchants and shops. It must support Android and Windows for merchant operations, Android and iOS for Owner Control, and a separate web admin dashboard. The merchant product manages sales, purchases, dynamic pricing, inventory, customers, suppliers, installments, receivables, payables, returns, exchanges, expenses, multiple money accounts, employee roles, shifts, approvals, invoices, and reports. Mobile is touch-first. Desktop is keyboard/mouse-first and optimized for cashier workflows. Owner mobile mode on Android and iOS is primarily monitoring plus approvals and branch overview. Respect platform-safe areas, native navigation expectations, and adaptive interaction patterns. Admin dashboard manages merchants, branches, subscriptions, devices, errors, support, activation, and audit logs. Keep the merchant UI extremely simple despite powerful internal logic.

---
# 17. Owner iOS Experience

Owner Control screens must be designed for both:
- Android
- iOS

Owner experience is not a full cashier clone.

Primary owner actions:
- view
- filter
- approve
- reject
- acknowledge
- review branch health

---

# 18. Staff Session UX

On the shared operational device:

## Lock Screen
Show:
- current branch
- current shift/session state

Employee enters:
- PIN

Only one operational employee is active at a time.

Switch Employee:
1. lock/end active session as policy requires
2. next employee enters PIN

---

# 19. Approval Fallback UX

If Owner approval is unavailable:

Show one of:
- Manager can approve within emergency limit
- Owner approval required
- Action blocked

The UI must always explain:
- requested value
- normal limit
- emergency limit
- who can approve

---
# 20. Solo Operator UX

If the active user is Owner:
- do not show "Request Owner Approval"
- show the action as Owner-authorized
- require PIN/biometric re-authentication only for configured sensitive actions

---

# 21. Revoked Employee UX

On reconnect, if the current employee is disabled:

Show:
> تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، ولا يمكن تنفيذ عمليات جديدة.

Actions:
- Lock Session
- Switch User

If offline transactions fall inside the revocation window:
- mark them as "Needs Owner Review" in audit/owner screens

---
# 22. Simplicity Design System Rules

## Primary Mental Model

Use business-language actions:

- بعت
- اشتريت
- قبضت
- دفعت
- صرفت

Avoid presenting the merchant with accounting structure before the action.

## Progressive Disclosure

Common screen:
- essential fields first

Advanced:
- collapsed
- "خيارات إضافية"
- contextual settings

Do not show 15 fields because the data model has 15 fields.

## One Primary Action

Each screen should have one obvious primary action.

Examples:
- Customer → قبض
- Supplier → دفع
- Sale → إتمام البيع
- Shift → إغلاق الوردية
- Approval → موافقة / رفض

## Reduce Cognitive Load

Prefer:
- numbers + labels
- direct business status
- clear alerts

Over:
- unexplained charts
- accounting abbreviations
- dense configuration
- excessive cards

---

# 23. Merchant Home — Required UX

Merchant operational Home should prioritize:

1. Quick Actions
   - بعت
   - اشتريت
   - قبضت
   - دفعت
   - صرفت

2. Today Snapshot
   - sales
   - collections
   - expenses

3. Attention
   - low stock
   - overdue money
   - shift issue
   - sync issue

4. Recent Activity

Do not use the Home screen as a menu for every feature.

---

# 24. Customer Profile — Commercial Memory

Customer profile should expose without requiring report navigation:

- current balance
- overdue amount
- last collection
- recent invoices
- last product prices where relevant
- quick action: بيع له
- quick action: سجل تحصيل
- quick action: أرسل كشف حساب / WhatsApp when enabled

---

# 25. Supplier Profile — Payment Workflow

Supplier profile should expose:

- current payable
- next due payment
- overdue amount
- recent purchases
- recent payments
- quick action: سجل دفع
- quick action: سجل شراء

---

# 26. Decision Inbox UX

Owner Decision Inbox must group items by urgency:

- يحتاج موافقة
- يحتاج مراجعة
- متأخر
- تنبيه مخزون

Every item shows:
- what happened
- where
- who
- value
- why attention is needed
- direct action

The Owner should not need to open multiple modules to understand the issue.

---

# 27. Data Freshness UX

Remote figures must show freshness unobtrusively.

Examples:
- الآن
- منذ دقيقتين
- آخر مزامنة 10:42 ص
- الفرع غير متصل

Do not display stale data as if guaranteed live.

---

# 28. First-Time Experience

First-time UX must guide the merchant to first value, not full configuration.

Recommended:
1. activate
2. choose business preset
3. confirm branch/business basics
4. add first product
5. complete first sale

Advanced settings come later.

Target:
> First sale under 3 minutes for a simple business setup.

---

# V4.3 Integrity UX States

Show remaining returnable quantity per original invoice line; split credit/refund and exchange net difference clearly. Preview revision effects before approval. Explain blocked cancellation when later transactions exist. Expose pending cheque versus cleared collection, unallocated credit, count freeze, close_pending_approval, recovery quarantine and restore reconciliation states. Owner remote operational shortcuts route to the authorized writer. Do not claim restored data is writable or current before reconciliation. No additional complexity is required in the common cash-sale path.
