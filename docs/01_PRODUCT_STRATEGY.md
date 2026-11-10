# Mini Business OS — Product Strategy v4.2

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Executive Summary

Mini Business OS هو تطبيق Cross-Platform لإدارة الأنشطة التجارية الصغيرة والمتوسطة التي تعتمد على البيع والشراء والمخزون والحسابات.

يعمل على:
- Android Mobile
- Windows Desktop

ويتم إدارته مركزيًا عبر:
- Web Admin Dashboard

المنتج يبدأ بقطاع مستلزمات الملابس والخياطة باعتباره أول Vertical للوصول للسوق، لكن الـCore نفسه عام لأي نشاط بيع وشراء.

---

# 2. Product Vision

> أن يصبح التطبيق الأداة اليومية الأساسية لصاحب المحل والتاجر بدل الدفتر والآلة الحاسبة وExcel والبرامج المحاسبية المعقدة.

---

# 3. Product Mission

تمكين صاحب النشاط من:
- البيع
- الشراء
- متابعة المخزون
- معرفة أرصدة العملاء
- معرفة مستحقات الموردين
- إدارة طرق الدفع
- متابعة الفروع
- متابعة الموظفين
- الموافقة على الاستثناءات عن بُعد
- معرفة أداء النشاط من أي مكان

بدون خبرة محاسبية.

---

# 4. Target Market

## Beachhead Market
تجار ومحلات مستلزمات الملابس والخياطة.

## Expansion
- الملابس
- الإكسسوارات
- السوبرماركت
- قطع الغيار
- الأدوات المنزلية
- المكتبات
- الكهرباء
- تجارة الجملة
- أي نشاط بيع وشراء

---

# 5. Generic Commerce Core

كل نشاط يعتمد على نفس الـCore:

- Products
- Sales
- Purchases
- Inventory
- Customers
- Suppliers
- Expenses
- Payments
- Receivables
- Payables
- Invoices
- Returns
- Exchanges
- Reports
- Shifts
- Approvals
- Audit Trail

---

# 6. Business Presets

الـPreset يغير defaults فقط، وليس الـCore.

مثال:

## Garment Supplies
- meter
- roll
- spool
- carton
- dozen
- multi-unit
- credit sales

## Supermarket
- barcode-first
- fast checkout
- cash sale default
- expiry/batch later

## Clothing
- barcode
- return rules
- variants later

## General Trade
- generic units
- flexible pricing
- credit terms

---

# 7. Platform Strategy

## Windows Desktop
للعمليات التشغيلية داخل المحل:
- cashier
- invoices
- purchases
- stock
- reports
- printing
- keyboard-first workflows

## Android Mobile
له وضعان:

### Operational Mode
للمحل الذي يعمل بالموبايل فقط.

### Owner Control Mode
لصاحب النشاط:
- read mostly
- approvals
- alerts
- branch dashboards
- business overview

---

# 8. Owner Experience

الـOwner يقدر يشوف:

- اليوم
- الأسبوع
- الشهر
- المبيعات
- المصروفات
- التحصيلات
- مستحقات الموردين
- ديون العملاء
- المخزون
- آخر العمليات
- الفروع
- الورديات
- الفروقات
- المرتجعات
- الخصومات
- الموافقات

ويقدر ينفذ:
- Approve
- Reject
- Acknowledge
- Review

بدون ما يكون Full Operational Cashier على الموبايل افتراضيًا.

---

# 9. Owner Value Proposition

> محلك معاك حتى لو مش موجود فيه.

---

# 10. Management by Exception

الـOwner لا يتلقى تنبيهًا على كل شيء.

يتلقى فقط:
- خصم فوق limit
- سعر تحت minimum
- مرتجع كبير
- إلغاء فاتورة
- مصروف كبير
- فرق خزنة
- تعديل فاتورة قديمة
- Stock adjustment كبير
- low stock
- payment overdue

---

# 11. Approval Engine

الـOwner يحدد قواعد مثل:

- discount > 5% → Manager
- discount > 10% → Owner
- price below minimum → Owner
- refund > 2,000 → Manager
- refund > 5,000 → Owner
- expense > 3,000 → Owner
- old invoice edit → Owner
- cash variance > 500 → Owner

---

# 12. Merchant Organization Model

```text
Merchant / Organization
├── Branch 01
├── Branch 02
└── Branch 03
```

الـOwner يستطيع رؤية:
- كل الفروع معًا
- كل فرع منفصل

---

# 13. Merchant Provisioning

المنتج Admin-Provisioned.

أي شخص لا يستطيع تثبيت التطبيق وتشغيل Business جديد بدون Activation.

Admin:
1. Creates Merchant
2. Creates Branch
3. Generates Activation Code / QR
4. Activates Operational Device

---

# 14. Dynamic Branding

كل Merchant يستطيع تخصيص:
- Business Name
- Logo
- Phone
- Address
- Tax info
- Invoice footer

التطبيق نفسه يظل App واحد.

White-label builds يمكن تقديمها لاحقًا كخدمة Premium.

---

# 15. Subscription Model

States:
- trial
- active
- past_due
- grace
- restricted
- suspended
- cancelled

## Recommended non-payment behavior
Restricted mode:
- data visible
- reports visible
- backup/export allowed
- new transactions blocked

لا يتم حذف البيانات بسبب عدم الدفع.

---

# 16. Pricing Strategy

Initial hypothesis:
- monthly
- annual
- branch-based or device-based tiering later

Possible tiers:
- Starter
- Pro
- Multi-Branch

---

# 17. North Star Metric

> عدد الأنشطة التي تسجل معاملات حقيقية أسبوعًا بعد أسبوع.

---

# 18. Activation Metric

User reaches first value when:

1. Business activated
2. First product added
3. First sale completed

Target:
- first sale in under 3 minutes

---

# 19. Key Product Metrics

- Weekly Active Merchants
- Transactions per Merchant
- Retention
- Invoice share rate
- Owner dashboard engagement
- Approval response time
- Subscription renewal
- Active branches
- Crash-free merchants
- Support tickets per merchant

---

# 20. Strategic Rules

1. القطاع الأول لا يقيّد الـCore.
2. Desktop وMobile منصتان أساسيتان.
3. Owner Remote ليس نسخة كاشير صغيرة.
4. Backend واحد لكل التجار.
5. كل Merchant Tenant مستقل.
6. لا حذف لتاريخ مالي معتمد.
7. كل الاستثناءات الحساسة تسجل.
8. التطبيق يظل بسيطًا حتى مع قوة النظام داخليًا.

---
# 21. V4 Execution Decisions

## Owner Platform
Owner Control must support:
- Android
- iOS

Merchant Operational V1 remains:
- Windows
- Android

## V1 Branch Writer Model
Each branch has one active Operational Writer at a time.

Multiple staff may use the same device sequentially using PIN.

This is an MVP simplification to protect:
- stock integrity
- invoice ordering
- shift reconciliation
- offline sync

Multi-device operational writing is a future expansion.

## Payments Position
Digital payment names in MVP are recording labels, not live financial integrations.

## Compliance Position
Simple configurable tax calculation is supported.
Direct ETA integration is deferred but must remain architecture-ready.

## Competitive Research
Detailed competitor analysis is required before GTM/pricing finalization, but it does not block Phase 0 technical implementation.

---
# 22. Owner Control Mutation Boundary

For V1, Owner Control is not a remote master-data editor.

It may:
- view
- filter
- approve
- reject
- acknowledge
- inspect

It may not directly change product master data, prices, stock quantities, or posted transactions.

This preserves the one-operational-writer strategy and prevents hidden sync conflicts.

---
# 23. Competitive Positioning

## Category

> **Owner-first Micro Business OS**

Not:
- Accountant-first ERP
- Feature-heavy accounting suite
- POS-only app

The product wins by being:
- easier to understand,
- faster to start,
- more useful every day,
- more owner-focused,
- more natural for credit-based merchant workflows.

---

# 24. Core Differentiators

## 24.1 Owner Pulse

Owner should understand the business in seconds.

Primary daily questions:
1. بعت كام؟
2. قبضت كام؟
3. ليا كام؟
4. عليا كام؟
5. إيه اللي محتاج قراري؟

Avoid chart-heavy dashboards when a direct answer is more useful.

## 24.2 Decision Inbox

Management by Exception becomes a first-class feature.

Examples:
- discount above limit
- cash variance
- large return
- old invoice correction
- unusual expense
- stock adjustment
- overdue payment
- critical low stock

The Owner should not monitor everything manually.

## 24.3 Credit & Collections as Daily Workflow

Receivables/Payables are not hidden accounting reports.

The daily product experience should expose:
- customer balances
- collections due
- overdue customers
- supplier amounts due
- upcoming payments

## 24.4 Business Memory

The product should remember useful commercial context such as:
- customer's last price
- payment history
- supplier history
- previous purchases
- pricing changes
- approvals
- branch patterns

This turns the product into the merchant's operational memory.

## 24.5 Business Presets

Do not ask:
> Which ERP modules do you want?

Ask:
> What type of business do you run?

Then configure sensible defaults.

## 24.6 Progressive Complexity

Default UI:
- minimal
- operational
- easy

Advanced capabilities should appear only:
- when configured,
- when relevant,
- when requested.

## 24.7 WhatsApp-Native Business Workflow

Sharing is not limited to invoices.

Future-ready workflows should include:
- send invoice
- send statement
- remind customer about due amount
- share balance
- send payment reminder

## 24.8 Data Freshness Trust

Owner dashboard must show last sync / freshness where remote data may be stale.

Never imply data is real-time if it is not.

---

# 25. UX Language Strategy

Default Arabic UX avoids unnecessary accounting terminology.

Preferred:
- بعت
- اشتريت
- قبضت
- دفعت
- صرفت
- ليا
- عليا

Advanced accounting terminology may exist in:
- detailed reports
- accounting mode later
- professional/export contexts

but not as the primary mental model for a small merchant.

---

# 26. Product Simplicity Rules

1. Every main screen should have one obvious primary purpose.
2. Prefer direct answers over dashboards full of charts.
3. Do not expose configuration before it is needed.
4. Do not force accounting terminology into daily workflows.
5. Do not require the merchant to understand modules.
6. Minimize required fields for common transactions.
7. Keep advanced fields behind "More options" when possible.
8. Default values must come from Business Preset and previous merchant behavior.
9. Common transaction should be finishable with minimal taps/keystrokes.
10. Complexity is allowed internally, not in the user's mental model.

---

# 27. Strategic Product Moat

## Acquisition
Fast setup and first useful sale.

Target:
> First sale in under 3 minutes.

## Habit
Owner Pulse + Decision Inbox create daily return behavior.

## Switching Cost
Over time the product accumulates:
- customer history
- prices
- balances
- supplier history
- stock history
- payment schedules
- employee performance
- approvals
- branch performance

The system becomes the business's operational memory.
