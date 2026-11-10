# Mini Business OS — Reporting & Analytics

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Reporting Principle

Reports must answer business questions, not imitate a complex accounting suite.

---

# 2. Common Filters

- Today
- Yesterday
- Week
- Month
- Custom Date Range
- Branch
- Employee
- Customer
- Supplier
- Product
- Category
- Payment Method
- Money Account

---

# 3. Sales Reports

- Gross Sales
- Net Sales
- Invoice Count
- Average Invoice Value
- Discounts
- Returns
- Sales by Product
- Sales by Category
- Sales by Employee
- Sales by Branch
- Cash vs Credit Sales

---

# 4. Profit Reports

MVP:
- Gross Profit Estimate
- Profit by Product
- Profit by Branch

Formula should use the approved inventory costing method.

Label estimates clearly if required source data is incomplete.

---

# 5. Inventory Reports

- Current Stock
- Stock Value
- Low Stock
- Out of Stock
- Stock Movements
- Adjustments
- Damage/Loss
- Physical Count Variance
- Slow Moving later

---

# 6. Customer Reports

- Receivables
- Overdue Customers
- Aging
- Collections
- Customer Sales History
- Top Customers

---

# 7. Supplier Reports

- Payables
- Upcoming Payments
- Overdue Supplier Payments
- Purchase History
- Supplier Payment History

---

# 8. Money Reports

- Money Account Balances
- Cash Drawer Movement
- Internal Transfers
- Payment Method Breakdown
- Cheques Pending
- Cheques Cleared/Bounced

---

# 9. Shift Reports

- Opening Cash
- Expected Cash
- Actual Cash
- Variance
- Cash Sales
- Cash Refunds
- Expenses
- Employee
- Branch

---

# 10. Approval Reports

- Discount Overrides
- Price Overrides
- Refund Approvals
- Emergency Overrides
- Stock Adjustment Approvals
- Shift Variance Approvals

---

# 11. Owner Consolidated Dashboard

Owner can view:

## All Branches
Consolidated totals.

## Per Branch
Branch-specific totals.

Always show:
- data freshness / last sync time

---

# 12. Export

MVP:
- PDF
- CSV

Later:
- XLSX
- scheduled reports

Export must respect:
- current filters
- branch permissions
- user role

---
# 13. Owner Pulse Metrics

Owner Pulse is not a full report.

It should be optimized for fast daily understanding:

- sales today
- collections today
- expenses today
- receivables total
- overdue receivables
- payables total
- due soon
- pending decisions
- branch sync freshness

---

# 14. Actionable Reporting

Where possible, reports should lead to action.

Examples:

Overdue Customer:
- Open customer
- Record collection
- Share statement/reminder

Low Stock:
- Open product
- Review movement
- Start purchase later

Cash Variance:
- Open shift
- Review transactions

Do not end every insight at a static chart.

---

# V4.3 Metric Semantics and Owner Boundary

Use contract §12 for net sales, cleared net collections, credit/advance separation, business-day timezone and per-branch watermarks. Do not double count checkout receipts as both sales cash and later collections. Owner report actions never write financial transactions on a read-only Owner device; route to the authorized operational writer. All Branches totals disclose stale/incomplete branches.
