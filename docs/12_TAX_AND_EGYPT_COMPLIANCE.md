# Mini Business OS — Tax & Egypt Compliance

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Purpose

توثيق الحدود بين:
- Tax Calculation داخل التطبيق
- Compliance Integration مع الأنظمة الحكومية

حتى لا يتم اعتبارهما نفس المتطلب.

---

# 2. MVP Tax Scope

Tax system is optional per Merchant.

Settings:
- taxes_enabled
- default_tax_rate
- prices_include_tax
- merchant_tax_number optional

Product:
- taxable
- exempt
- custom tax category later

Invoice should preserve:
- subtotal before tax
- discount
- taxable amount
- tax amount
- total

---

# 3. Historical Snapshot Rule

Every posted invoice stores the applied tax snapshot.

Changing Merchant tax settings later must not alter historical invoices.

Returns/corrections reverse the tax values derived from the original transaction.

---

# 4. Egypt Compliance Direction

The architecture must distinguish future support for:

## B2B
Electronic Invoice integration.

## B2C
Electronic Receipt integration.

These direct integrations are **not MVP requirements**.

---

# 5. MVP Non-Goals

MVP does not:
- submit invoices to ETA
- request ETA UUIDs
- digitally sign tax documents
- integrate directly with e-Receipt POS submission
- validate tax registration automatically

---

# 6. Future Adapter Design

Create future interfaces such as:

- ComplianceProvider
- ElectronicInvoiceAdapter
- ElectronicReceiptAdapter

Business invoice domain must remain independent from a specific government API.

---

# 7. Compliance Disclaimer

Tax rules and ETA onboarding requirements can change.

Before implementing production ETA integration:
- verify current ETA technical specifications
- verify merchant legal scope
- review tax treatment with qualified tax/accounting professionals

---

# V4.3 Calculation Contract

Contract §6 defines line-level taxable/exempt, rate and mode snapshots, discount-before-tax allocation and cumulative partial-return rounding. Persist these fields on sale/purchase lines and revisions; invoice taxAmount alone is insufficient. ETA integration and legal-compliance certification remain outside this documentation correction.
