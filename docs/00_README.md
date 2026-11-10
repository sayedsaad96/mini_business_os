# Mini Business OS — Documentation Pack v4.3

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

هذه النسخة هي **Design Baseline v4.3** بعد مراجعة الاتساق. الجاهزية الإنتاجية مشروطة بتنفيذ واختبار عقود سلامة البيانات؛ تحديث الوثائق لا يعني اكتمال الكود.

# Product Vision

> نظام تشغيل تجاري خفيف للمحلات والتجار، يعمل على الديسكتوب والموبايل، ويجمع البيع والشراء والمخزون والحسابات والمتابعة والإدارة عن بُعد بدون تعقيد ERP.

---

# Approved Platform Scope

## Merchant Operational App
- Windows Desktop
- Android Mobile

## Owner Control Experience
- Android
- iOS

## Platform Administration
- Web Admin Dashboard

> iOS في V1 مخصص أساسًا للـOwner Control وليس كنقطة كاشير تشغيلية كاملة.

---

# Approved V1 Operating Model

## One Operational Writer Per Branch

كل فرع لديه **جهاز تشغيلي أساسي واحد في نفس اللحظة** في V1.

يمكن أن يحتوي الفرع على عدة موظفين:
- Cashier
- Manager
- Accountant

لكن على الجهاز التشغيلي:
- يوجد Operational Session واحدة نشطة فقط في نفس اللحظة.
- الموظفون يتناوبون باستخدام PIN.
- لا يوجد Offline Multi-Writer بين جهازين تشغيليين في نفس الفرع في V1.

Owner/Viewer devices يمكن أن تكون متعددة حسب الخطة.

---

# Approved Identity Model

## Cloud Identity
للأشخاص الذين يحتاجون Remote Access:
- Owner
- Remote Manager

## Local Operational Staff Profile
لموظفي المحل:
- Employee ID
- Role
- PIN
- Branch Membership
- Permission Limits

لا يحتاج كل Cashier إلى Cloud Auth مستقل في V1.

---

# Approved Approval Strategy

Normal operations لا تتوقف بسبب Owner Remote.

مثال افتراضي:

- Cashier Limit → Auto Approve
- Manager Limit → Manager PIN حتى Offline
- Above Manager Limit → Owner Approval
- Optional Emergency Override → Manager ضمن حد واضح ومُسجل
- Above Emergency Cap → Block

لا يوجد Unlimited Offline Bypass.

---

# Approved Payment Scope

طرق مثل:
- InstaPay
- Vodafone Cash
- Bank Transfer
- Wallet
- Cheque

هي **Manual Recorded Payment Methods في MVP**.

لا يوجد في MVP تكامل مباشر مع:
- البنوك
- InstaPay APIs
- المحافظ
- Payment Gateways

التكاملات الحقيقية Deferred/Future.

---

# Approved Tax Scope

MVP يدعم Tax Calculation بسيط واختياري:
- Tax enabled/disabled per Merchant
- Default tax rate
- Inclusive/Exclusive pricing
- Taxable/Exempt products

أما التكامل المباشر مع منظومة ETA:
- e-Invoice
- e-Receipt

فهو Deferred Requirement وليس جزءًا من MVP.

---

# Approved Data Precision

## Money
لا تستخدم floating point.

## Quantities
الكميات القابلة للكسور مثل:
- meter
- kilogram
- liter

تستخدم Fixed-Scale Decimal/Integer Representation أيضًا.

---

# Approved Activation Security

- One-time activation token
- Cryptographically random
- 10-minute default expiry
- Rate limited
- Maximum attempts
- Linked to Merchant + Branch + Activation Type
- Manual code قوي وليس PIN قصير
- Token invalidated after successful activation

---

# Approved Backup Model

Sync ليس Backup.

يدعم النظام:
- Local Export Backup
- Validation before restore
- Safety backup before restore
- Cloud Backup كميزة لاحقة/Pro

---

# Files

1. `01_PRODUCT_STRATEGY.md`
2. `02_MVP_PRODUCT_SPEC.md`
3. `03_UX_UI_BRIEF.md`
4. `04_PRD.md`
5. `05_SYSTEM_ARCHITECTURE.md`
6. `06_ADMIN_CONTROL_PLANE.md`
7. `07_ROLES_APPROVALS_SHIFTS.md`
8. `08_INVENTORY_PRICING_ENGINE.md`
9. `09_PAYMENTS_RECEIVABLES_PAYABLES.md`
10. `10_RETURNS_CORRECTIONS_AUDIT.md`
11. `11_FLUTTER_IMPLEMENTATION_SOP.md`
12. `12_TAX_AND_EGYPT_COMPLIANCE.md`
13. `13_REPORTING_AND_ANALYTICS.md`
14. `14_BACKUP_RECOVERY.md`
15. `15_SYNC_CONFLICT_STRATEGY.md`
16. `16_EMPLOYEE_ONBOARDING.md`

---

# Core Rule

> Simple for the merchant, strict and auditable underneath.

---
# V4.1 Minor Decisions

## Owner Control Editing Boundary
Owner Control is read-mostly plus approvals.

In V1 it does **not** directly edit:
- product master data
- default product price
- product units
- inventory quantities
- posted business transactions

Such changes must be performed from the Operational App or through a future explicitly designed remote-edit workflow.

## Solo Operator Rule
If the active operational user is the Owner:
- Owner permissions apply locally.
- The Owner does not request remote approval from himself.
- Owner-authorized actions can proceed offline within Owner permissions.
- All sensitive actions remain audited.

## Employee Disable While Offline
If an employee is disabled remotely while the branch device is offline:
- the device cannot know immediately;
- previously created offline transactions remain recorded;
- on reconnect, employee status is refreshed before allowing further work;
- the active session is locked/terminated if the employee is disabled;
- transactions created after the server-side `disabled_at` but before the device learned the revocation are flagged for Owner audit.

## Backup Destination
Backup export uses the operating system's standard Save/Share flow:
- Windows: user-selected file location
- Android: system file picker/share sheet
- iOS: Files/share sheet

Direct Google Drive/Dropbox integration is not required in MVP.

---
# V4.2 Product Differentiation Decisions

## Core Competitive Position
Compete on **clarity, speed, owner control, and daily usefulness** — not on having more ERP modules.

## Five Primary Business Actions
The core language of the product is:

- بعت
- اشتريت
- قبضت
- دفعت
- صرفت

Advanced accounting terminology must not dominate the default UX.

## Owner Pulse
The Owner home experience must prioritize:

- مبيعات اليوم
- المقبوض
- ليا
- عليا
- محتاج انتباهك

## Decision Inbox
Approvals and exceptions are a first-class product surface, not a buried settings/report feature.

## Credit & Collections First
Customer receivables, supplier payables, collections and due payments are part of the daily home experience.

## Progressive Complexity
Simple by default.
Advanced only when needed.

## Business Presets
The user selects how the business works; the product configures sensible defaults instead of asking the merchant to understand ERP modules.

## Transparency
Owner views must clearly show data freshness / last sync.

## Activation Target
First useful sale target remains under 3 minutes.

# V4.2 Core Product Rule

> **Simple by default. Owner-first. Merchant language. Powerful internally.**

Any future feature that makes the common merchant workflow significantly harder must justify that complexity explicitly.

---

# V4.3 Review Resolution

Read [Business Integrity Contract](18_BUSINESS_INTEGRITY_CONTRACT.md) before implementation. It resolves quantity/cost scaling, ledger signs, payments/schedules, returns/revisions, approvals, branch ownership, atomic sync, writer replacement and backup reconciliation.

Additional references:
- [Competitive Positioning](17_COMPETITIVE_POSITIONING_AND_SIMPLICITY.md)
- [Review Resolution and Acceptance Map](19_REVIEW_RESOLUTION_MATRIX.md)

Canonical Phase 6 = receipts/expenses/shifts, Phase 7 = returns/corrections, Phase 8 = roles/approvals, Phase 9 = Owner, Phase 10 = Admin/subscriptions, Phase 11 = recovery/release QA. Production activation/auth/entitlement and sync foundations are dependencies developed from the start, not postponed to final phases.
