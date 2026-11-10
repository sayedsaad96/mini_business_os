# Phase 3 Design Specification: Parties Engine (Customers, Suppliers & Money Accounts)

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview & Business Intent

In accordance with:
- `docs/00_README.md`, `docs/02_MVP_PRODUCT_SPEC.md`
- `docs/03_UX_UI_BRIEF.md` (Sections 24 & 25: Commercial Memory & Supplier Payment Workflow)
- `docs/04_PRD.md` (BR-004, BR-006, BR-007)
- `docs/09_PAYMENTS_RECEIVABLES_PAYABLES.md` (Money Accounts & Receivables/Payables)
- `docs/11_FLUTTER_IMPLEMENTATION_SOP.md` (Phase 3: Customers + Suppliers)

Phase 3 implements the **Parties & Balances Engine**:
1. **Customers (`CustomersTable`):** Contact details, credit limit, opening balance, and live debtor/creditor balances.
2. **Suppliers (`SuppliersTable`):** Commercial details, contact person, opening balance, and live payables balances.
3. **Money Accounts (`MoneyAccountsTable`):** Cash drawers, bank accounts, and mobile wallets (InstaPay, Vodafone Cash) as required by BR-004.
4. **Party Ledger Transactions (`PartyTransactionsTable`):** Immutable party subledger record (not a full general ledger) backing all party balance modifications.
5. **Commercial Memory & Quick Payment/Collection Dialogs:** Rapid "قبض" (collect from customer) and "دفع" (pay supplier) workflows affecting both the party's ledger balance and the selected Money Account.

---

## 2. Core Business Rules

1. **BR-004:** All money movements must target or source a specific `MoneyAccount` (e.g. Cash Drawer, InstaPay, Vodafone Cash, Bank).
2. **BR-006:** Customer balance derives from transactions (opening balance + full invoices - collections - sales credit notes + customer cash refunds).
3. **BR-007:** Supplier balance derives from transactions (opening balance + full purchases - payments - purchase credit notes + supplier cash refunds received).
4. **BR-019 (V4 Precision Rule):** Zero floating-point arithmetic. All balances, transactions, and limits are stored in integer minor units (`Money(minorUnits)`).
5. **Beachhead Defaults:**
   - Pre-seeding a default "عميل نقدي عام" (General Cash Customer) so counter sales do not require entering customer information.
   - Pre-seeding a default "درج الكاشير / الخزينة الرئيسية" (Primary Cash Drawer) linked to the operational branch.

---

## 3. Database Schema (Drift 2.x)

### 3.1 CustomersTable (`customers_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn` (multi-tenant isolation)
- `name`: `TextColumn` (customer/atelier/workshop name)
- `phone`: `TextColumn` nullable (contact phone)
- `address`: `TextColumn` nullable (location/city)
- `notes`: `TextColumn` nullable
- `creditLimit`: `IntColumn` nullable (in piastres / minor units)
- `openingBalance`: `IntColumn` (default: 0; signed: positive = customer owes merchant, negative = merchant owes customer)
- `currentBalance`: `IntColumn` (default: 0; signed minor units)
- `isActive`: `BoolColumn` (default: true)
- `createdAt`: `DateTimeColumn` (default: currentDateAndTime)
- `updatedAt`: `DateTimeColumn` (default: currentDateAndTime)

### 3.2 SuppliersTable (`suppliers_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn`
- `name`: `TextColumn` (factory/wholesaler/distributor name)
- `phone`: `TextColumn` nullable
- `address`: `TextColumn` nullable
- `contactPerson`: `TextColumn` nullable (sales rep or distributor manager)
- `notes`: `TextColumn` nullable
- `openingBalance`: `IntColumn` (default: 0; signed: positive = merchant owes supplier, negative = advance credit)
- `currentBalance`: `IntColumn` (default: 0; signed minor units)
- `isActive`: `BoolColumn` (default: true)
- `createdAt`: `DateTimeColumn`
- `updatedAt`: `DateTimeColumn`

### 3.3 MoneyAccountsTable (`money_accounts_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn`
- `branchId`: `TextColumn` nullable (references `Branches.id`)
- `name`: `TextColumn` (e.g. "درج الكاشير", "فودافون كاش", "إنستاباي", "حساب البنك الأهلي")
- `type`: `TextColumn` (enum string: `cash`, `bank`, `wallet`, `pos_terminal`)
- `openingBalance`: `IntColumn` (default: 0; minor units)
- `currentBalance`: `IntColumn` (default: 0; minor units)
- `isDefault`: `BoolColumn` (default: false)
- `isActive`: `BoolColumn` (default: true)
- `createdAt`: `DateTimeColumn`
- `updatedAt`: `DateTimeColumn`

### 3.4 PartyTransactionsTable (`party_transactions_table.dart`)
- `id`: `TextColumn` (UUID primary key)
- `merchantId`: `TextColumn`
- `branchId`: `TextColumn` (references `Branches.id`)
- `partyType`: `TextColumn` (`customer` or `supplier`)
- `partyId`: `TextColumn` (customer or supplier ID)
- `transactionType`: `TextColumn` (`opening_balance`, `invoice`, `payment_collection`, `payment_settlement`, `adjustment`, `return`)
- `amount`: `IntColumn` (positive minor units)
- `direction`: `TextColumn` (`debit` [مدين] or `credit` [دائن])
- `moneyAccountId`: `TextColumn` nullable (references `MoneyAccounts.id`)
- `referenceId`: `TextColumn` nullable (receipt or invoice reference)
- `notes`: `TextColumn` nullable
- `createdAt`: `DateTimeColumn`

---

## 4. Domain & Data Architecture

```
lib/features/parties/
├── domain/
│   ├── models/
│   │   ├── customer.dart
│   │   ├── supplier.dart
│   │   ├── money_account.dart
│   │   └── party_transaction.dart
│   └── repositories/
│       └── party_repository.dart
├── data/
│   └── repositories/
│       └── party_repository_impl.dart
└── presentation/
    ├── cubit/
    │   ├── parties_cubit.dart
    │   └── parties_state.dart
    └── screens/
        ├── parties_list_screen.dart
        ├── customer_form_screen.dart
        ├── supplier_form_screen.dart
        ├── party_detail_screen.dart
        └── dialogs/
            └── payment_collection_dialog.dart
```

---

## 5. UI & Presentation Specifications (Arabic RTL)

1. **Parties List (`PartiesListScreen`):**
   - KPI metrics:
     - **إجمالي الآجل عند العملاء (Receivables):** Total positive customer balances.
     - **إجمالي مستحقات الموردين (Payables):** Total positive supplier balances.
   - Tabs: "العملاء (Customers)", "الموردين (Suppliers)", "الخزائن وحسابات الأموال (Money Accounts)".
   - Search bar by name or phone, and filter chips ("الكل", "عليهم مبالغ / مستحق", "خالص").
   - Customer and Supplier cards with phone, balance (green for credit, red for debt), and quick actions.

2. **Customer / Supplier Form (`CustomerFormScreen` / `SupplierFormScreen`):**
   - Name, phone, address, notes.
   - For customer: optional credit limit (حد الائتمان الأقصى).
   - Initial opening balance: "رصيد افتتاحي سابق" with radio (مدين عليه / دائن له).
   - Atomically records initial party transaction and updates balance.

3. **Party Detail & Commercial Memory (`PartyDetailScreen`):**
   - Header with prominent balance card, phone with direct call / WhatsApp action button.
   - Quick action bar: "سجل تحصيل / قبض" (for customer) or "سجل سداد / دفع" (for supplier).
   - Statement of Account (كشف حساب تفصيلي) listing all transactions in chronological order.

4. **Payment / Collection Dialog (`PaymentCollectionDialog`):**
   - Amount in EGP (`Money`).
   - Destination/Source Money Account dropdown (`MoneyAccount`: Cash drawer, InstaPay, Vodafone Cash, Bank).
   - Notes & Reference number.
   - Atomically updates both the party's balance and the money account balance.
