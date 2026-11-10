# Mini Business OS — Returns, Corrections & Audit

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Four User Actions

- Edit/Correct Invoice
- Return
- Exchange
- Cancel Invoice

---

# 2. Draft Invoice

Editable freely.

Can be deleted.

---

# 3. Posted Invoice

No hard delete.

Correction creates revision.

---

# 4. Invoice Correction

User sees:
**Edit Invoice**

Internally:
- revision
- difference calculation
- stock correction
- financial correction
- audit event

---

# 5. Return

Return fields:
- source invoice
- item
- quantity
- condition
- reason
- settlement

---

# 6. Return Condition

- resaleable
- damaged
- opened
- inspection

If resaleable:
- stock + quantity

If damaged:
- damaged stock movement

---

# 7. Return Settlement

- cash refund
- wallet
- bank
- customer credit
- reduce outstanding balance
- exchange

---

# 8. Exchange

Internally:
- Return
- New Sale
- Exchange Link

User sees one exchange flow.

---

# 9. No-Receipt Return

Search purchase by:
- customer
- phone
- date
- product
- amount
- recent purchases

If unverified:
- create unverified return
- approval required according to policy

---

# 10. Return Policy

Business can define:
- days allowed
- exchange period
- non-returnable categories
- special conditions

---

# 11. QR Receipt

Invoice can include QR to:
- digital receipt
- return policy
- invoice reference

QR should use secure token, not raw sensitive data.

---

# 12. Cancel Invoice

Requires:
- reason
- permission
- automatic reversal

Status:
- cancelled

Invoice remains visible.

---

# 13. Stock Count Corrections

Physical count differences create adjustments.

---

# 14. Audit Trail

Every sensitive transaction records:
- user
- role
- branch
- device
- timestamp
- before
- after
- reason
- approval reference

---

# 15. Invoice Timeline

Example:

Created
↓
Payment
↓
Discount Approval
↓
Correction
↓
Partial Return
↓
Exchange

---
# 16. Tax Preservation on Corrections

If taxes are enabled:
- returns must reverse the relevant tax proportion
- invoice corrections must preserve original tax snapshot
- historical tax values must not be recomputed from today's tax configuration

---

# V4.3 Posting Contract

Implement contract §5–6 with source_invoice_item_id and cumulative remaining return quantity, original tax/discount/conversion/cost snapshots, split return settlements and immutable InvoiceRevision delta bundles. Return credit and cash refund are distinct ledger events. Purchase returns reduce supplier debt. Damaged returns never reduce saleable inventory twice. Cancellation after later dependent operations is blocked in MVP and routed to a corrective flow. Stock movement vocabulary and independent lifecycle dimensions follow the contract.
