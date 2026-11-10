# Phase 6 Design Specification: Receipts, Disbursements, Operating Expenses & Cash Drawer / Shift Reconciliation

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

**Date:** 2026-09-08  
**Author:** Antigravity / Senior Flutter Architect  
**Status:** Ready for Implementation  
**Target:** Local-First Receipts ("قبضت"), Supplier Disbursements ("دفعت"), Operating Expenses ("صرفت"), Internal Account Transfers, and Cash Drawer Shift Reconciliation

---

## 1. Objectives & Business Requirements

In accordance with PRD (FR-010, FR-011, FR-013, FR-014, FR-020, BR-004), SOP Section 11, Section 28 ("Merchant Language Layer"), Section 29 ("Owner Pulse"), and Document 07 (`07_ROLES_APPROVALS_SHIFTS.md`):

1. **"قبضت" (Payment Collection Voucher - سند قبض):**
   - Streamlined collection flow from customers who have outstanding credit/receivables ("ليا عند العملاء").
   - Merchant selects or searches customer, chooses destination money account (Cash Drawer, Bank, InstaPay, Vodafone Cash), enters amount and reference details.
   - Atomically credits customer debt (`currentBalance -= amount`), debits money account (`currentBalance += amount`), logs `party_transactions`, and appends audit log.

2. **"دفعت" (Supplier Disbursement Voucher - سند صرف / سداد مورد):**
   - Streamlined settlement flow for supplier payables ("عليا للموردين").
   - Merchant selects supplier, chooses source money account, enters amount and reference details.
   - Atomically debits supplier payable (`currentBalance -= amount`), credits money account (`currentBalance -= amount`), logs `party_transactions`, and appends audit log.

3. **"صرفت" (Operating Expenses - مصروفات تشغيلية):**
   - Immediate operational expense capture (Rent, Utilities, Wages/Salaries, Packaging, Transport, Maintenance, Hospitality, Government/Licenses, Miscellaneous).
   - Dedicated `Expenses` table and repository.
   - Atomically deducts expense amount from target money account (`currentBalance -= amount`), inserts `expenses` record, and logs audit log.

4. **Internal Money Account Transfer (تحويل بين الخزائن والحسابات - FR-014):**
   - Transfer money between internal accounts (e.g. Cash Drawer to Bank Deposit, or Drawer to Vodafone Cash).
   - Dedicated `MoneyTransfers` table.
   - Atomically debits source account and credits destination account without skewing sales, purchases, or expense metrics.

5. **Cash Drawer Shifts & Reconciliation (إقفال الخزينة والوردية - FR-020):**
   - Track physical cash drawers per branch/device.
   - Shift opening: record opening cash balance.
   - Live shift calculation: $\text{openingCash} + \text{cashSales} + \text{cashCollections} - \text{cashDisbursements} - \text{cashExpenses} \pm \text{cashTransfers} = \text{expectedCash}$.
   - Shift closing: cashier enters physical cash counted; system calculates variance ($\text{actualCash} - \text{expectedCash}$), alerts on deficit/surplus, updates shift status to `closed`, and logs audit log.

6. **Owner Pulse Dynamic Integration:**
   - Wire Home Screen Owner Pulse cards with live real-time queries for today's sales, collections, customer receivables, and supplier payables.
   - Wire the 5 Core Action buttons ("بعت", "اشتريت", "قبضت", "دفعت", "صرفت").

---

## 2. Mathematical & Accounting Rules

All amounts are strictly managed in integer minor units (piastres / قرش) via the immutable `Money` primitive:
- **Customer Collection ("قبضت"):**
  $$\text{Customer Balance}_{\text{new}} = \text{Customer Balance}_{\text{old}} - \text{Amount}$$
  $$\text{Money Account Balance}_{\text{new}} = \text{Money Account Balance}_{\text{old}} + \text{Amount}$$
- **Supplier Payment ("دفعت"):**
  $$\text{Supplier Balance}_{\text{new}} = \text{Supplier Balance}_{\text{old}} - \text{Amount}$$
  $$\text{Money Account Balance}_{\text{new}} = \text{Money Account Balance}_{\text{old}} - \text{Amount}$$
- **Expense ("صرفت"):**
  $$\text{Money Account Balance}_{\text{new}} = \text{Money Account Balance}_{\text{old}} - \text{Amount}$$
- **Internal Transfer:**
  $$\text{Source Account Balance}_{\text{new}} = \text{Source Account Balance}_{\text{old}} - \text{Amount}$$
  $$\text{Destination Account Balance}_{\text{new}} = \text{Destination Account Balance}_{\text{old}} + \text{Amount}$$
- **Shift Expected Cash:**
  $$\text{Expected Cash} = \text{Opening Cash} + \text{Cash Sales} + \text{Cash Collections} - \text{Cash Disbursements} - \text{Cash Expenses} + \text{Cash Transfers In} - \text{Cash Transfers Out}$$
- **Shift Variance:**
  $$\text{Variance} = \text{Actual Cash Counted} - \text{Expected Cash}$$

---

## 3. Database Schema (Drift 2.x)

### 3.1 `Expenses` Table (`expenses_table.dart`)
```dart
@DataClassName('ExpenseEntry')
class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get moneyAccountId => text().references(MoneyAccounts, #id)();
  TextColumn get categoryId => text()(); // rent, utilities, salaries, packaging, transport, maintenance, hospitality, government, other
  TextColumn get categoryName => text()(); // e.g. "إيجار المحل", "مرتبات ويوميات"
  IntColumn get amount => integer()(); // minor units
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))(); // cash, bank_transfer, wallet, other
  TextColumn get recipientName => text().nullable()();
  TextColumn get receiptNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get expenseDate => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

### 3.2 `MoneyTransfers` Table (`money_transfers_table.dart`)
```dart
@DataClassName('MoneyTransferEntry')
class MoneyTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get fromAccountId => text().references(MoneyAccounts, #id)();
  TextColumn get toAccountId => text().references(MoneyAccounts, #id)();
  IntColumn get amount => integer()(); // minor units
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

### 3.3 `CashShifts` Table (`cash_shifts_table.dart`)
```dart
@DataClassName('CashShiftEntry')
class CashShifts extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get userId => text().nullable().references(Users, #id)();
  TextColumn get deviceId => text().nullable().references(Devices, #id)();
  IntColumn get shiftNumber => integer()();
  DateTimeColumn get openedAt => dateTime()();
  IntColumn get openingCash => integer()(); // minor units
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get expectedCash => integer().nullable()(); // minor units
  IntColumn get actualCash => integer().nullable()(); // minor units
  IntColumn get variance => integer().nullable()(); // actual - expected
  TextColumn get status => text().withDefault(const Constant('open'))(); // open, closed
  TextColumn get closingNotes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
```

---

## 4. UI/UX Workflow & Screen Architecture (Arabic RTL)

1. **`ReceiptVoucherScreen` (`/receipts/new`):**
   - Header: "سند قبض نقدية وتحصيل (قبضت)".
   - Customer picker showing phone and current outstanding balance.
   - "سداد كامل المستحق" (Pay Full Balance) button to instantly prefill amount.
   - Money Account selector (Drawer, Bank, Wallet, etc.).
   - Payment method chips (نقدي، إنستاباي، فودافون كاش، تحويل بنكي).
   - Reference & notes fields.
   - Primary action button "تسجيل سند القبض".

2. **`DisbursementVoucherScreen` (`/disbursements/new`):**
   - Header: "سند صرف وسداد مورد (دفعت)".
   - Supplier picker showing phone and current payable debt.
   - "سداد كامل المستحق للمورد" shortcut.
   - Source Money Account selector.
   - Payment method chips.
   - Reference & notes fields.
   - Primary action button "تسجيل سند الصرف".

3. **`ExpenseFormScreen` (`/expenses/new`):**
   - Header: "تسجيل مصروف تشغيلي (صرفت)".
   - Horizontal category selector chips with icons and Arabic labels.
   - Amount keypad/input.
   - Money account selector.
   - Recipient name, receipt number, notes.
   - Primary action button "حفظ المصروف".

4. **`ExpensesListScreen` (`/expenses`):**
   - Metrics banner: "إجمالي المصروفات في الفترة".
   - Filter by date range (اليوم، هذا الأسبوع، هذا الشهر) and by category.
   - Expense cards showing category icon, name, recipient, date, account used, and amount.

5. **`CashShiftScreen` (`/shifts`):**
   - State 1: No active shift -> "بدء وردية جديدة" (Opening Cash input, Open Shift button).
   - State 2: Active shift -> Real-time summary dashboard:
     - Opening Cash
     - Cash Sales (مبيعات نقدية)
     - Cash Collections (مقبوضات نقدية)
     - Cash Disbursements (مدفوعات موردين)
     - Cash Expenses (مصروفات تشغيلية)
     - Cash Transfers (تحويلات نقدية)
     - Expected Cash in Drawer (المتوقع بالدرج)
   - Closing action: "إقفال الوردية والخزينة":
     - Enter physical cash counted.
     - Live variance readout (مطابق / عجز [سالب] / زيادة [موجب]).
     - Optional closing notes.
     - Confirm & Close button.
   - Past shifts history log.

6. **`MoneyTransferDialog`:**
   - Source account, destination account, transfer amount, reference, notes.

---

## V4.3 Cash Ledger Completion

Replace manual category sums with MoneyAccountMovement filtering by drawer/shift. Include cash customer refunds and cash paid at purchase checkout, besides later supplier disbursements; each movement counted once. Shift stores money_account_id and all cash-originating documents/movements store shift_id. Opening counted cash is a snapshot, not a second deposit. Staff switch closes the prior shift. Above-limit variance uses close_pending_approval and freezes further drawer posting. Test all cash paths, both signs of variance, transfers and no double counting against contract §7.
