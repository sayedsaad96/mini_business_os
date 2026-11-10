# Mini Business OS — Review Resolution Matrix v4.3

2026-11-10. Status: documentation corrected; implementation and release verification remain required. Normative source: [Business Integrity Contract](18_BUSINESS_INTEGRITY_CONTRACT.md).

| Review finding | Binding resolution | Implementation evidence required |
|---|---|---|
| Fractional MWA and sub-piastre cost | Contract §2; Phase 0/2/5 | Fractional and repeated carrying-value tests |
| Supplier return sign | §3/5; Phase 7 | Credit and paid purchase return reconciliation |
| Post-commit enqueue gap | §10; SOP and sync corrected | Crash before/after commit + duplicate delivery |
| Locally invented activation identity | §9; Phase 1 | Server redemption retry/replay and canonical IDs |
| Missing invoice correction implementation | §5; Phase 7 spec and tasks | Paid invoice revision + immutable history |
| Repeated return / missing line reference | §5; Phase 7 schema | Cumulative caps and duplicate post |
| Backup versus newer cloud history | §11; backup and sync docs | Stale backup and wrong-branch restore |
| Shared master data across offline branches | §9; architecture/inventory/parties | Branch ownership and aggregate isolation |
| Partial ledger versus full invoice | §3; Phase 3/4/5 | Rebuild ledger/projection agreement |
| Allocations/installments/advance credit | §4; payment and transaction specs | Cross-invoice partial allocation and reversals |
| Incomplete drawer formula / staff handover | §7; Phase 6 tasks | Refund/purchase payment and pending close |
| Cancellation after later operations | §5; Phase 7 | Dependency guard and repeat reversal |
| Missing tax snapshot and rounding policy | §6; tax/transaction specs | Mixed exemption and partial-return residues |
| UI-only approval enforcement | §8; Phase 8 tasks | Direct use-case bypass denial |
| Membership/employee overrides/PIN | §8; onboarding and Phase 8 | Explicit branch and lockout tests |
| Offline old device after replacement | §9–10; admin/sync | Retired epoch quarantine and recovery |
| Count while selling / variable rolls | §2/7; inventory | Count freeze and actual-meter entry |
| Out-of-order and partial cloud posting | §10 | Dependency gap and atomic bundle ingestion |
| Revoked device blocking historical upload | §10 | Restricted recovery intake |
| Subscription grace and untrusted clock | §10 | Expiry/rollback/recovery upload |
| Audit overclaim / unencrypted backup | §11 | Server evidence and authenticated encryption |
| Duplicate numbering after restore | §12 | Epoch/sequence uniqueness and recovery |
| Undefined Owner totals/freshness | §12; reporting | Net totals and per-branch watermark |
| Inconsistent phase numbering | §13; SOP | Delivery traceability |

## Review boundaries

These edits change design requirements only; they do not migrate the app database, implement server/RLS policies, execute Flutter tests or certify production readiness. Required release scenarios are in contract §14. Existing code must be assessed against this baseline before migration/rollout.
