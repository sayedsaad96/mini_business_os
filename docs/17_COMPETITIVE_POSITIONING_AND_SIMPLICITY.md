# Mini Business OS — Competitive Positioning & Simplicity

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Strategic Position

Mini Business OS must not compete by claiming:
- more modules,
- more accounting screens,
- more ERP complexity.

The strategic position is:

> **Owner-first Micro Business OS — not accountant-first ERP.**

The product wins when a merchant can understand and act faster than with a traditional business suite.

---

# 2. Core Promise

> اعرف شغلك ماشي إزاي واتصرف بسرعة — من غير ما تكون محاسب.

Alternative internal positioning:

> Powerful underneath. Simple for the merchant.

---

# 3. The Five Questions

The Owner experience must answer:

1. بعت كام؟
2. قبضت كام؟
3. ليا كام؟
4. عليا كام؟
5. إيه اللي محتاج قراري؟

If the product cannot answer these quickly, it is failing the core positioning.

---

# 4. The Five Actions

The default operational language is:

- بعت
- اشتريت
- قبضت
- دفعت
- صرفت

These actions may map internally to complex business/accounting entities.

The user does not need to understand those entities first.

---

# 5. Differentiator 1 — Owner Pulse

Owner Pulse is the daily business health view.

Not a chart wall.

It should prioritize:
- today's sales
- today's collections
- today's expenses
- receivables
- payables
- pending attention
- branch freshness

Goal:
> Understand the business in seconds.

---

# 6. Differentiator 2 — Decision Inbox

The owner should manage by exception.

Instead of manually checking every module, surface:
- discount over limit
- below-minimum price
- large refund
- cash variance
- unusual expense
- old invoice correction
- stock adjustment
- overdue customer
- important supplier due
- critical low stock

Goal:
> The system tells the owner what needs attention.

---

# 7. Differentiator 3 — Credit & Collections First

Credit-based merchant workflows are first-class.

Customer:
- current balance
- overdue
- last collection
- recent invoices
- quick collection
- statement/reminder

Supplier:
- current payable
- overdue
- next due
- quick payment
- recent purchases

These must not be buried only inside reports.

---

# 8. Differentiator 4 — Commercial Memory

The product becomes the memory of the business.

Examples:
- last selling price for this customer
- recent product prices
- customer buying history
- supplier payment history
- previous approvals
- stock movement history
- branch behavior

Over time this creates operational switching cost.

---

# 9. Differentiator 5 — Business Presets

Ask:
> بتشتغل في إيه؟

Then configure relevant defaults.

Examples:

## Garment Supplies
- meter
- roll
- spool
- carton
- dozen
- credit-heavy workflow

## Supermarket
- barcode-first
- quick cash sale
- stock alerts

## Clothing
- piece
- returns
- variants later

Preset changes defaults, not core architecture.

---

# 10. Differentiator 6 — Progressive Complexity

Simple first.

Advanced when needed.

The product should not show:
- every permission,
- every tax option,
- every inventory configuration,
- every accounting concept

during first use.

Common operations must remain obvious.

---

# 11. Differentiator 7 — WhatsApp-Native Workflows

WhatsApp should support real merchant workflows, not only invoice sharing.

Examples:
- share invoice
- send customer statement
- remind about overdue payment
- share current balance
- send due-payment reminder

MVP can begin with share flows; richer automation can follow.

---

# 12. Differentiator 8 — Trust Through Freshness

Offline is expected, not a unique selling point by itself.

The differentiator is honest visibility.

Owner sees:
- live/current
- last synced
- branch offline
- stale data warning when relevant

Never pretend stale data is real-time.

---

# 13. Simplicity Laws

## Law 1
One screen = one obvious job.

## Law 2
One common action should require the minimum reasonable information.

## Law 3
Do not expose the database model to the user.

## Law 4
Do not require accounting knowledge for daily operation.

## Law 5
Use defaults from business type and previous behavior.

## Law 6
Advanced options are contextual.

## Law 7
Prefer direct answers to decorative analytics.

## Law 8
Every alert should explain the next action.

## Law 9
Every empty state should guide the next useful step.

## Law 10
Do not add a feature if it makes the common flow harder without clear value.

---

# 14. Competitive Anti-Pattern

Do not become:

> "A smaller Daftra/Odoo."

Feature parity is not the strategy.

Necessary capabilities such as:
- offline
- branches
- inventory
- permissions
- installments

are table stakes.

Differentiation comes from:
- easier mental model
- faster execution
- owner-centric decisions
- credit/collection visibility
- contextual business memory
- business-specific defaults
- trust and clarity

---

# 15. Acquisition, Habit, Moat

## Acquisition
Fast setup.

Target:
> First useful sale in under 3 minutes.

## Habit
Owner Pulse + Decision Inbox.

The owner has a reason to open the app daily.

## Moat
Operational history accumulates:
- customer pricing
- balances
- purchases
- collections
- supplier history
- stock
- employee behavior
- approvals
- branch performance

The app becomes the business memory.

---

# 16. Product Review Checklist

Before approving any new feature ask:

1. Does this help the merchant sell, buy, collect, pay, spend, or decide?
2. Can it be hidden until relevant?
3. Does it introduce accounting jargon?
4. Does it add fields to a common flow?
5. Can Business Preset provide a default?
6. Can the system remember context instead of asking again?
7. Does it improve Owner Pulse or Decision Inbox?
8. Is it a real differentiator or only feature parity?
9. Does it work clearly in Arabic?
10. Can a non-accountant understand it immediately?

If a feature fails this review, redesign it before implementation.
