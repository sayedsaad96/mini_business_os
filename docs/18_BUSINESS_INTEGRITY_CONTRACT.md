# Mini Business OS — Business Integrity Contract v4.3

Status: normative design baseline, 2026-11-10. These requirements are not evidence of implemented or tested behavior.

## 1. Authority and scope

This contract resolves the November documentation review. Precedence: this contract, PRD, numbered domain documents, phase specifications, phase plans. Older implementation examples are not exemptions. A feature is production-ready only after its acceptance scenarios pass on supported platforms. Scope remains Windows/Android operations, Android/iOS Owner Control, and separate Web Admin. No new banking or ETA integration is introduced.

## 2. Quantity, cost and rounding

Quantity is rawValue / scale; conversions use positive rational numerator/denominator, never binary floating point. Reject results not representable at the base unit precision; do not silently truncate. Discrete base units reject fractional pieces. Snapshot conversion and quantity scale on every invoice and return line. Parse decimal user input as strings; double conversion is presentation-only and never feeds calculation or persistence.

Maintain branch/product inventory quantity and inventory carrying value in integer accounting precision (1/10000 currency major unit, i.e. 0.0001 EGP); posted customer money remains integer minor units. Use checked integer/rational intermediates. Average cost is derived from carrying value / physical base quantity, not repeatedly rounded to piastres. Allocate rounding residues deterministically, with half-up rounding at posting; the last allocation receives the residual so allocations sum exactly to the source total.

For a common quantity scale S, existing raw quantity q, incoming raw quantity n, existing carrying value V and net incoming cost T in accounting precision:
- new quantity = q + n
- new carrying value = V + T
- derived unit cost = (V + T) * S / (q + n)
- sale carrying cost = V * soldRaw / q, rounded once at accounting precision; if all stock is sold, consume all remaining V.

Example: 1.5m (raw 1500, scale 1000) purchased for 150 EGP has unit cost 100 EGP/m. A 100-piece pack costing 0.50 EGP has unit cost 0.005 EGP, retained internally. Invoice discounts must be allocated to lines before cost capitalization. For MVP, prohibit negative tracked stock. Sales of untracked products do not create inventory movements. No landed-cost allocation or recoverable-tax accounting is claimed in MVP; purchase lines explicitly record capitalized cost separately from tax, and profit is labeled estimated when cost data is incomplete.

Variable rolls: MVP records actual received base meters and roll count as optional descriptive metadata; it does not promise individual roll tracking. Fixed packaging may use rational conversion; a variable roll must not be stored as a fixed conversion factor. Base unit/precision cannot change after posted movements in MVP; create a replacement product with audited stock migration instead.

## 3. Ledgers and balance signs

PartyTransactions is a party subledger, not a full general-ledger/double-entry accounting system. Record full invoice liability and separate settlements, including initial payments. Materialized currentBalance, paidAmount and remainingAmount are rebuildable projections, not independently editable sources.

| Event | Customer balance (positive = owes merchant) | Supplier balance (positive = owed by merchant) | Money account |
|---|---:|---:|---:|
| Sale invoice | +total | — | — |
| Customer receipt | -amount | — | +amount |
| Sales credit note | -credit | — | — |
| Cash refund to customer | +refund | — | -refund |
| Purchase invoice | — | +total | — |
| Supplier payment | — | -amount | -amount |
| Purchase credit note | — | -credit | — |
| Refund received from supplier | — | +refund | +refund |

Thus a fully paid sale returned for cash creates a credit note plus refund, leaving customer balance unchanged. A credit purchase return reduces supplier payable. For customer postings debit increases the signed balance; for supplier postings credit increases it. Each entry stores its signed balance delta as well as display direction. Opening balances are immutable opening entries; later changes use adjustments.

Add MoneyAccountMovement with merchant_id, branch_id, account_id, transaction_id, signed_amount, currency, shift_id when drawer-related, actor/session/device IDs, effective_at and recorded_at. All account changes, including openings and transfers, create movements. Transfers create balanced source/destination movements atomically and never revenue/expense. V1 transfers are within one branch and currency. Shared bank accounts across branches are read-only consolidated views of branch-owned subaccounts, not a shared mutable offline balance.

## 4. Payments, allocations, schedules and cheques

Payment is independent of any single invoice: id, party_id/type, direction, method, account_id, currency, amount, status, actor, branch, device, timestamps. PaymentAllocation links payment_id to invoice_id and optionally schedule_item_id, amount, allocation_id and reversal reference. Enforce same merchant/party/currency, positive amounts, no allocation beyond available payment or invoice debt. Allocate oldest due first by default; manual allocation is permitted. Excess remains identifiable unallocated credit/advance. Anonymous cash customers cannot carry credit or installments.

PaymentSchedule has invoice_id, revision_id, currency and schedule items with stable IDs, due date and amount. Item amounts sum to financed amount; partial payments derive item paid/outstanding status from allocations. No arbitrary balance edits. Reallocations append reversal plus new allocation. Returns/corrections reverse affected allocations, apply credit to open debt first, and move surplus to party credit or explicitly refund it. Recompute only unpaid schedule portions with an audited revision; preserve settled history. Open credit has no fabricated due date and is excluded from overdue aging.

Cheque lifecycle: pending, cleared, bounced, cancelled. Pending cheque is recorded in a non-spendable clearing account and does not settle invoice debt or count as collected cash. Clearing creates the actual settlement and bank movement once. Bounce/cancel of pending cheque creates no settlement; a reversal after clearance creates compensating bank and allocation entries and restores debt. Reports distinguish pending instruments from cleared collections. No automatic bank verification is implied.

## 5. Returns, exchanges, cancellation and revisions

ReturnItem requires source_invoice_item_id for verified returns, original conversion/quantity/tax/discount/cost snapshots, and base quantity. Inside the posting transaction validate cumulative net returned quantity <= original quantity after revisions. Duplicate requests use stable transaction IDs. Unverified returns have no fabricated source; require approval, reason, manually authorized value/cost and separate reporting.

A sale return creates a credit note and restores inventory at original issued cost for saleable goods. Damaged goods create an inbound non-saleable movement and corresponding write-off, leaving saleable quantity unchanged; never deduct saleable stock a second time. Supplier return deducts available stock at current carrying cost; difference from supplier credit value is an explicit return valuation adjustment, not a hidden average-cost reset.

Return settlement may split between debt reduction, party credit and multiple refund accounts, with total settlement equal to the credit note. Refund cannot exceed available credit. Exchange posts return + replacement sale + allocation of return credit + net payment/refund in one atomic business transaction. Do not record two full cash payments when only a difference changes hands.

InvoiceRevision stores id, invoice_id/type, prior_revision_id, revision_number, immutable before/after line snapshots, reason, actor, approval_id, created_at and business_transaction_id. Preview and approve the complete delta, then append stock/value, tax, party and allocation corrections atomically. Posted original lines and settled payment history remain immutable. New lines use current tax rules; unchanged/reversed original lines retain original tax snapshots. An amendment affecting quantities already returned must be rejected or resolved through an explicit linked return reversal first. Revision totals and projections are rebuilt from events.

MVP permits cancellation only when no subsequent payment, return, exchange or revision exists beyond the original posting bundle. Reverse the original payment and stock effects once; reject duplicate cancellation and insufficient stock for purchase cancellation. When later events exist, route to linked return/correction instead. V1 does not backdate inventory replay: corrections post at current operational time, preserving original invoice effective date separately.

Canonical lifecycle dimensions are separate: posting_state draft/posted/cancelled; return_state none/partial/full; payment_state unpaid/partial/paid; purchase receipt_state ordered/partial/received (partial receipt UI deferred). Do not overload one status with all meanings. Stock movement types: opening, purchase, sale, sale_return, purchase_return, damage, loss, adjustment_in, adjustment_out, reversal. Interbranch stock transfer is deferred.

## 6. Tax snapshots and totals

Each invoice line snapshots taxable/exempt, rate basis points, inclusive/exclusive mode, original unit net/gross price, line discount, allocated invoice discount, taxable base, tax amount and total. Invoice total equals sum of posted line totals. Allocate invoice discount before tax, proportionally to eligible lines. Inclusive tax is extracted from discounted gross; exclusive tax is added to discounted net. Exempt lines receive no tax. Preserve original tax snapshots on reversals. Cumulative partial returns cannot reverse more tax/discount/value than originally posted; final return absorbs rounding residual. Changing merchant configuration never recalculates history. Tax calculation does not imply ETA compliance.

## 7. Shifts, sessions and counts

Each drawer movement requires shift_id. Sales paid at checkout, later receipts, purchase payments, supplier settlements, expenses, refunds and transfers all use the same movement ledger. Expected cash = opening counted cash + signed drawer movements during the shift, excluding the opening snapshot itself. Opening snapshot is not a second account deposit. Account funding uses a separate transfer/opening entry. Shift close compares actual with expected; signed variance is preserved and approval limits evaluate its absolute value.

V1 staff switch closes/reconciles the current cashier shift before opening the next; manager PIN override does not change cashier/session ownership. Above-limit variance enters close_pending_approval: no new drawer writes; next shift waits for valid approval or configured emergency cap. It is never silently closed by bypassing policy. Solo Owner still must satisfy integrity checks.

Stock count freezes selected products from stock-affecting operations on the branch writer while counted and reviewed. Count posting validates the snapshot version, creates adjustment movements with valuation and audit, then releases the freeze. Cancelled count releases locks without stock changes. Draft sales containing frozen products cannot post. Counts have count_id, snapshot/version, counted quantities, reviewer and posted adjustment links.

## 8. Identity, permissions and approvals

Separate cloud identity from local operational employee profile; map explicitly, never grant Owner merely from device activation. Initial Owner enrollment requires authenticated server-authorized enrollment and creation of a local PIN. EmployeeBranchMembership represents any explicit subset of branches; null never grants all branches. Permission policy supports role defaults and employee overrides with version and limits per action. Viewer has no writes; no implicit total ordering grants accountant manager permissions.

Use an adaptive password KDF (Argon2id or platform-supported equivalent), per-user random salt, device-keystore protected secret, persistent attempt throttling and temporary lockout. Never sync PINs or expose credentials to Admin or backups without protection. Four-digit PIN is only a local convenience under these controls; Owner pairing and cloud auth use stronger credentials.

Every posting use-case checks actor, branch, device writer epoch, session, permission, entitlement and required approval before mutation. UI dialogs are not enforcement. Owner bypass applies only to approval thresholds, not tenant boundaries, validation, stock rules or audit. Approval binds actor, action, entity/revision, canonical payload hash, requested amount, policy version, expiration and unique approval ID. Any relevant payload/policy change requires reevaluation. Consume the approval once in the same posting transaction.

Remote requests/decisions are separate append-only events; state is pending/approved/rejected/expired/cancelled/consumed. First valid authorized decision wins via server compare-and-set; decision delivery never posts a sale automatically. Branch writer validates then consumes it. Emergency override requires explicit enabled per-action cap, eligible manager, reason and audit. No unlimited fallback. Staff/role/policy mutations from Owner Control are control-plane actions only; product/price/stock edits remain operational.

## 9. Activation, ownership and writer replacement

Production activation is online server-side atomic redemption of a random, short-lived, one-time token. Persist canonical server merchant_id/branch_id/device registration and signed entitlement, never locally generated merchant/branch replacements. Retry after uncertain network result uses a device-bound redemption idempotency key. Successful server redemption can return the same result only to the bound device. Demo constants exist only in isolated debug/test builds and separate demo storage, with no production cloud sync.

Branch operational product/catalog/party data is branch-owned in V1 (branch_id required), with merchant-level consolidated reporting; no cross-branch shared mutable product or party balance. Merchant-wide catalog templates are read-only seeds copied to branch-local IDs. Customer same phone in two branches is two branch accounts; no automatic deduplication or cross-branch credit settlement. Future shared catalog/party model requires explicit migration and coordination. Cloud Owner can manage permitted staff/policies; these are versioned server-authoritative control data.

Each activation has writer_epoch. Planned replacement requires old writer online, outbox drained, shift closed, old epoch retired, then new epoch issued and snapshot downloaded. Disaster replacement explicitly warns that unsynced old-device transactions are unavailable; retire epoch server-side and audit recovery point before activating replacement. An offline lost device cannot be stopped immediately. Events from retired epochs enter a quarantine/recovery inbox and never automatically alter live balances. Recovery imports approved missing events once as current compensating entries with provenance. Never silently discard local evidence or merge two writer histories.

## 10. Atomic posting and synchronization

One local DB transaction includes document/items, all stock/value and account/party movements, allocations, projection updates, approval consumption, audit and outbox event. Crash before commit leaves none; crash after commit leaves a retryable outbox. No post-commit enqueue gap.

Outbox events contain transaction_id/event_id, schema version, merchant/branch/device, writer_epoch, device_sequence, payload hash, dependency IDs and retry metadata. Unique (merchant_id,event_id) plus payload hash: identical retry acknowledges prior commit, same ID/different payload is an integrity failure. Server atomically validates tenant/branch/epoch and applies the complete posting bundle plus server projections. Do not expose partially synced invoices to dashboards. Upload dependencies before referencing events; gaps wait or enter diagnostics, never get ignored. Read models advance a per-branch acknowledged watermark only after complete bundles. Track business effective_at, device recorded_at and server received_at separately.

Reconnect refresh order: device status, staff/role/policy revocations, entitlement, then outbox. A disabled employee is locked against new writes; previously committed employee-revocation-window events are retained and flagged rather than erased. Device revocation uses a restricted recovery intake to preserve committed history even when normal credentials are blocked; retired writer epochs remain quarantined. Device clock is untrusted: timestamp comparison is indicative, supplemented by sequence and last trusted sync; uncertain windows are labeled for review, not treated as proof.

Cached signed entitlement defines valid_until, offline_grace_until and allowed operations. After grace, restrict new financial postings, while allowing read/export/backup and delivery/recovery of committed outbox. No per-sale cloud requirement and no indefinite offline billing bypass. Clock rollback triggers revalidation/restricted mode using trusted server time plus monotonic elapsed time where available. Revocation cannot be instantaneous while offline.

## 11. Backup, restore and audit protection

Backup includes consistent DB snapshot and outbox, event IDs/sequences, branch/device/epoch, watermark, schema/app/format versions, checksum and encrypted sensitive content. Exclude reusable device/cloud secrets and plaintext/PIN credentials; require device reauthentication and staff credential re-enrollment as needed. Encrypt export with authenticated encryption and a user-supplied recovery passphrase; missing passphrase is not recoverable by support. Checksum alone detects corruption, not authenticity or confidentiality.

Restore validates merchant AND branch, schema/migrations, format, checksum/authentication tag, free space and event metadata before replacement. Pause writers/sync, create a safety snapshot, restore to staging, verify invariants, then atomically swap or roll back. Existing cloud identity/entitlements are refreshed rather than rolled back from backup.

A live cloud-linked branch requires online reconciliation before restored writes: fetch cloud events after backup watermark, merge by stable event ID/hash, recover unacknowledged outbox, rebuild projections, verify balances and invoice sequence, then resume current authorized writer epoch. Never replay an old backup as new sales or replace newer cloud balances. New-device restore follows replacement protocol. If offline, allow read/export of restored data only until reconciliation. Local-only demo restore may resume independently in demo storage.

Audit is append-only through application and server permissions; local database possession is not cryptographic proof of tamper resistance. Server-received event hashes and immutable ingestion metadata provide verification; any stronger tamper-evident claim requires a separately implemented and tested signing/key-protection design.

## 12. Numbering, freshness and reports

Generate document number within posting transaction using branch + document type + writer epoch + monotonic counter, unique per merchant. UUID is technical identity; number is a human reference. Preserve counters across restore via reconciliation. Server rejects collisions. No count+1 outside a transaction.

Owner Pulse: sales today = posted net sales less credits by business date, excluding tax; collected today = cleared customer money receipts including checkout, less customer money refunds, excluding internal transfers and pending cheques. Show tax separately where needed. Receivables = sum positive customer balances, customer credits separately; payables = sum positive supplier balances, supplier advances separately. Do not net one party's credit against another's debt. Reports use branch business timezone/date boundaries and one acknowledged watermark per branch; All Branches shows per-branch freshness and flags incomplete/stale totals. Profit uses line net revenue minus posted inventory cost and disclosed adjustments; expenses shown separately.

Owner Control reports may suggest collection/purchase actions, but operational posting is available only on the authorized branch writer. Read-only Owner devices open context or route to the operational app; they cannot accidentally become a second writer.

## 13. Canonical delivery sequence

| Phase | Scope | Release dependency |
|---|---|---|
| 0 | Precision, schema, migrations, posting/outbox/security contracts | Foundation |
| 1 | Server provisioning/activation, local Owner enrollment, device/entitlement baseline | Required for real activation |
| 2 | Branch-owned products/units, stock ledger/value, freeze/count | Foundation |
| 3 | Parties, account ledger, full-invoice ledger, allocation/schedule contracts | Before transaction modules |
| 4 | Sales, payments, tax snapshots, draft/posted lifecycle | Uses posting permission hooks |
| 5 | Purchases, payables, correct MWA | Uses same ledger contracts |
| 6 | Receipts, disbursements, expenses, transfers and shifts | Drawer reconciliation |
| 7 | Returns, exchanges, cancellation and revisions | Preserves all prior ledgers |
| 8 | Full staff policy UI, local/remote approval workflow | Enforcement hooks exist earlier |
| 9 | Owner Control, Pulse, Decision Inbox, read models | Both Android/iOS |
| 10 | Full Admin console and subscription operations | Server security exists from Phase 1 |
| 11 | Recovery, replacement, reporting/export and end-to-end release qualification | Sync is developed throughout, not first added here |

Existing Phase 0–8 filenames retain these numbers. Minimal production backend, RLS, writer registry and idempotent ingestion ship alongside dependent features. No public production rollout after only local phase tests.

## 14. Required release scenarios

These are required future implementation checks, not tests run by editing this document:
1. Fractional 1.5m/150 EGP purchase and 0.005 EGP per-piece costing retain correct inventory value across repeated sales/returns.
2. Mixed taxable/exempt, inclusive/exclusive, line/invoice discount and repeated partial returns reconcile exactly to original totals.
3. Fully paid, partially paid and credit invoices produce matching party/account ledgers; later receipts allocate across invoices without double counting.
4. Purchase return reduces payable; paid purchase refund creates correct bank receipt and supplier balance.
5. Repeated return, return above remaining quantity, repeated cancellation and same-ID altered payload are rejected atomically.
6. Exchange changes cash by net delta and posts both inventory legs exactly once; revision after payment preserves allocation history.
7. All drawer flows including checkout purchase payments and customer refunds reconcile; staff switch and pending variance cannot bypass shift policy.
8. Crash before/after local commit, server commit before ACK, reordered dependencies and duplicate delivery neither lose nor duplicate transactions.
9. Viewer/direct use-case bypass, wrong branch/tenant, reused/expired approval, changed basket and changed policy are denied; offline emergency stays capped.
10. Two branches edit their own seeded catalogs independently; consolidated balances never imply a shared offline writer.
11. Restore stale backup against newer cloud, restore to wrong branch, corrupt/wrong-passphrase backup and old-device reconnection after replacement follow recovery rules.
12. Employee revocation preserves committed events, flags uncertain time windows and blocks new writes; expired entitlement still permits recovery upload/export.
13. Tenant and branch authorization are verified server-side for all tables, child-row relationships, object storage and owner aggregates; device credentials cannot act as Owner/Admin.
14. Activation retries cannot provision duplicate merchants/branches, demo tokens cannot activate production, and replacement cannot silently merge retired epochs.

Release requires unit/integration/security/fault-injection and supported-platform evidence for these scenarios. Documentation completion alone is not implementation completion.
