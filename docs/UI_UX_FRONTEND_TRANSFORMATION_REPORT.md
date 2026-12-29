# Mini Business OS · UI/UX and frontend transformation review

29 December 2026 · Working tree based on a4f738e with existing local edits · **Decision requested before production changes**

**الخلاصة** — أوصي باتجاه «دفتر اليوم». نحتفظ بأفعال التاجر المألوفة مثل «بعت» و«قبضت»، ونقدّم حالة الوردية والمبلغ المحصّل وما يحتاج تدخّلًا. أول تغيير مطلوب هو إظهار طرق الدفع كاملة على الهاتف وتحسين وضوح النصوص الصغيرة، ثم تبسيط الرئيسية. [جرّب الاتجاهات الثلاثة](UX_DIRECTIONS.html). الصور أدناه من اختبار Flutter ببيانات وهمية. لا تشمل تجربة ميدانية أو اعتمادًا للإصدار.

## Scope and confidence

The product helps a shopkeeper answer what changed, what is owed and what to do next, while cashiers transact quickly offline and owners distinguish current from cached branch information. Preserve Arabic verbs, local operation, merchant/branch isolation, approval authority and exact money/quantity arithmetic. [Integrity contract](18_BUSINESS_INTEGRITY_CONTRACT.md) precedes [PRD](04_PRD.md), [UX brief](03_UX_UI_BRIEF.md), [simplicity](17_COMPETITIVE_POSITIONING_AND_SIMPLICITY.md) and earlier plans. [README](../README.md) describes Windows and Android operations. Contract scope also includes iOS owner and separate web administration. The [commercial rollout](release/commercial-implementation-2026-12-27-ar.md) and phased value notes introduce plan-dependent tools. Check visibility under actual entitlements before moving shortcuts.

**Evidence boundary.** Indexed Markdown under docs, sampled relevant sections, scanned Flutter source and operator markup. Register covers 37 route declarations including redirects, 44 screen files, 11 view files including shared loading, and 14 dialog files. Inline interaction references are a source index, not a guarantee of runtime reachability. Not all documents were read end to end. No exhaustive audit of generated files, PDFs, every widget state or deployed role. No real customer data, live posting or production code edits.

**Fresh runs.** Flutter 3.50.1 Windows host, software widget renderer and in-memory SQLite. 29/29 existing tests passed sequentially via `flutter test --no-pub --concurrency=1 test/widget_test.dart test/features/sales/pos_screen_test.dart test/app`. Separate temporary capture adapted the POS test with Cairo and symbol fonts, fixture owner, one 35 EGP item, desktop 1200×900 then resized open checkout to 360×800, DPR 1. This path stops before posting. SDK lock and disk constraints required a temporary local tool copy. An early capture left a teardown timer, resolved by settling the test harness. No installed Windows, Android or iOS device walkthrough, browser sign-in, hardware, real keyboard, screen reader, field research or current profile run. Static risks below require reproduction. This is not a release sign-off.

## Current visual evidence and reproducible findings

|Current evidence|Reproduce and diagnose|Proposed comparison and gate|
|---|---|---|
|[Home](ux-evidence/home.png) · P1|Open activated home as owner at 1200. Four KPI cards, five action tiles, three outlined tools and a row of links compete before decisions. Collection subtitle and role truncate. [Home](../lib/app/screens/merchant_home_screen.dart) L505, 653, 800, 1379.|Study A. Keep role readable, one primary sale action, collection secondary and a dated exception list. Move occasional tools into labeled groups. Preserve one-step selling.|
|[POS](ux-evidence/pos.png) · P1|Tap بعت and add the fixture product. Two short search prompts share a line, both ellipsized. [POS](../lib/features/sales/presentation/screens/pos_screen.dart) L168, 211–247, 291 uses 3:2 panes from 800 and fixed 76 compact padding.|Study B. Keep distinct scanner and search behavior with permanent labels. Measure cart bar height. Test scanner after corrections and resize at 799/800/801 without losing cart.|
|[Desktop payment](ux-evidence/payment.png) and [compact payment](ux-evidence/payment360.png) · P1|Open payment, resize to 360. All three Arabic methods truncate. [Tabs L280–282](../lib/features/sales/presentation/dialogs/sale_checkout_dialog.dart) combine icon, gap and ellipsized text inside 44-high tabs. Truncation can pass overflow tests.|Use نقدي، آجل، مقسّم with explanatory text below. Stack full-width choices at large scale. Check every label with text layout and screen reader, preserve entered values on switch.|
|P1 contrast|Home L1096–1105 uses 11 px faint group headers. [Colors](../lib/core/design/app_colors.dart) L53–87. Calculated sRGB contrast #8C929A on white 3.14:1 and #6B7280 on #181D23 3.51:1. Token pairs, not sampled pixels.|Use secondary for instructional copy. Require 4.5:1 normal text, 3:1 large text and essential non-text boundaries on actual surfaces.|
|P1 keyboard risk|[AppCard](../lib/core/ui/app_card.dart) L95 → [Pressable](../lib/core/ui/pressable.dart) L28–47 uses MouseRegion and GestureDetector without its own focus action. A child may supply one. Tab through every tappable card.|Add focus and activation only where absent. One stop, visible outline, one activation, focus restored.|
|P2 motion risk|POS L227–247 uses animated padding and slide on first cart item. Pressable already honors disabled animations. Compare with OS reduced motion enabled.|Keep feedback without sliding. No hidden scan result, no layout jump after keyboard opens.|

![Compact checkout showing clipped payment methods](ux-evidence/payment360.png)

### Scorecard

**65/100 provisional design assessment** (78/120, equal weights, rounded). Each row is a reviewer estimate from 0–10. 0 unusable, 5 works with material friction, 7 sound with identifiable gaps, 9 independently verified across supported contexts, 10 verified including edge cases. Target 9 each = 90/100. Scores are not measured user outcomes. Performance has low confidence and uses historical evidence only.

|Category|Now → target|Evidence, change and verification|
|---|---|---|
|Visual hierarchy|7 → 9|Consistent Cairo and emerald, crowded home. Compare first-action recognition.|
|Originality|6 → 9|Strong local verbs, repeated generic tiles. Test ledger recall without logo.|
|Task UX|7 → 9|Direct sale, ambiguous payment labels. Count wrong choices.|
|Navigation|7 → 9|Adaptive rail and overlapping shortcuts. Measure find time for backup and return.|
|Consistency|7 → 9|Shared theme with local spacing. Review paired component goldens.|
|Responsive|6 → 9|Real split and compact structures, truncated tabs. Run breakpoint matrix.|
|Accessibility|5 → 9|Faint text and uncertain focus. Verify contrast and keyboard journey.|
|Motion|6 → 9|Reduced press exists, cart behavior needs checking. Compare motion settings.|
|Architecture|8 → 9|Router guards and feature Cubits, large views. Verify isolated rebuilds.|
|Runtime|7 → 9|Historical search under 100 ms, frame data missing. Repeat profile.|
|Maintainability|6 → 9|Repeated presentation logic and large files. Test extracted contracts.|
|Polish|6 → 9|Clear amount hierarchy with clipped hints. Review Arabic and English extremes.|

### Research applied

Used local documentation and design-token guidance, Node source indexing and luminance calculation, PowerShell, Flutter widget testing and golden capture, image inspection and standalone HTML studies. [Shopify POS](https://help.shopify.com/en/manual/sell-in-person/getting-started/smart-grid) suggests configurable frequent tasks. Use bounded role favorites without moving payment actions. [Android list-detail](https://developer.android.com/develop/adaptive-apps/guides/list-detail) informs preserving selection across pane changes. [Windows accelerators](https://learn.microsoft.com/en-us/windows/apps/design/input/keyboard-accelerators) informs discoverable shortcuts. [Flutter testing](https://docs.flutter.dev/ui/accessibility/accessibility-testing) and [WCAG 2.2](https://www.w3.org/TR/WCAG22/) guide checks for contrast, target size, focus visibility and financial error prevention. Web AA target minimum is 24 CSS px subject to exceptions. Adopt 48 logical touch targets for Android and 44 pt for iOS as internal design targets. No conformance claim.

## Design proposals and decision

[Open the three Arabic interactive studies](UX_DIRECTIONS.html) locally. Switch tabs, change the sample quantity and preview the review step. Synthetic data only. These are concept slices of different tasks, not approved replacements or a working transaction system.

|Direction|Visual and interaction model|Best fit and trade-off|Cost|
|---|---|---|---|
|A · دفتر اليوم|Quiet ivory ledger, Cairo 16/24, emerald verbs, aligned figures, thin dividers. Shift and two actions above exceptions. Rail on wide layouts, bottom destinations on phones. Expand a row in place.|Best general merchant fit. Immediate tasks and dated facts. Too sparse for continuous scanning unless POS gets a dedicated view.|M|
|B · محطة البيع|Ink blue, white, dense 14/20 rows with tabular figures, permanent cart, command strip. Keyboard and scanner first. Flash the changed quantity once.|Fast repeat sales. Higher shortcut training cost and less room for owner analysis.|L|
|C · صندوق القرارات|Warm paper, dark umber, 18/28 editorial headings. Queue then evidence then explicit review. Keep next item stationary when updating.|Best for an owner comparing branches. A queue without sales context would hide everyday work.|M–L|

**Choose A as the common shell.** Keep B's cart and keyboard pattern inside POS and C's evidence comparison inside Owner, using A's colors and fonts. Never rearrange actions automatically during a shift. Test with five cashiers and three owners before broader rollout. Compare the same ten-item sale, a partial payment and a stale approval against today's UI. Target zero wrong payment modes or stale approvals and 20% lower median completion time, recording errors and assistance separately. No interviews or speed gains are claimed.

### Design system and components

Extend [semantic colors](../lib/core/design/app_colors.dart), [tokens](../lib/core/design/design_tokens.dart), [icons](../lib/core/design/app_icons.dart) and [themes](../lib/app/app_theme.dart). Keep primitive → semantic → component mapping. Use #14171A / #F3F4F6 for primary text on white / #181D23, #525860 / #9CA3AF for secondary. Reserve faint for nonessential decoration. Emerald #0A7A5A with white gives 5.32:1. Cash in, cash out, stale, pending, denied and posted each need words and a distinct symbol. Never mask a negative amount with an absolute value. Use light/dark golden pairs.

Keep Cairo in both languages. Use 14/22 metadata, 16/24 body, 20/30 section and 28/40 amount, weights 400/600/700. Align decimals, isolate bidirectional IDs, test minus signs, Arabic digits and long names. Preserve scaled integers and existing formatting logic. Use 4/8/12/16/24/32 spacing, 8 for controls, 12 for panels, 16 for sheets. Use borders for groups and one shadow for overlays. Rounded Symbols at 20–24 inside 48 logical targets. Mirror navigation arrows only when directional.

|Priority and dependency|Today and proposed contract|Alternative and acceptance|
|---|---|---|
|P1 S · tokens|AppCard and Pressable delegate taps to gestures. Give interactive cards one accessible name, button role, visible ring, hover and keyboard activation.|Use a native button when possible. Enter and Space activate once, disabled never activates.|
|P1 M · layout|PageLayout, SectionHeader, AppModeSwitcher, ActiveStaffBadge and shell share scope and adaptive action slots. Keep session outside breakpoint branches.|Collapse secondary actions into a labeled menu. No role loss through rotation.|
|P1 M · payments|Unify price, quantity, LineTaxButton, ReturnQuantityButton, roll picker and invoice notes under labeled fields with units, errors and stable cursor.|Full-page editor for long keyboards. Invalid input keeps draft and points to the first error.|
|P1 M · feedback|State views, LoadingView, AppSnackBar, StatusPill, SyncStatusBadge/sheet, DataFreshnessBadge, operator banner and subscription monitor distinguish local save from sync and failure.|Inline persistent retry for unresolved errors. Offline never reads as synchronized.|
|P2 M · reporting|KpiCard and ReportKpiCard share amount, scope, trend, freshness and redaction slots. Keep report-specific calculations separate.|Use ledger rows for secondary figures. Unknown value never appears as zero.|
|P2 M · discovery|SearchField, commercial tools, feature gates and replacement alert offer clear query, scope, reason and next step.|Explicit submit for scanner, delayed search only for typing. Latest response wins, hidden features never leak.|
|P1 S · auth|PIN cooldown and switch/override dialogs retain action context and explain wait without disclosing secrets.|Route for complex authorization. Lock dismisses protected content and focus returns safely.|

**Layout proposal.** Four columns below 600 with 16 gutters, eight at 600–839 with 20 gutters, twelve from 840 with 24 gutters. Allow split view only when both panes measure comfortably, including at 200%. Prefer a single scroll body in landscape with a reachable submit. Use directional insets and logical traversal. Support mouse, Tab/Shift+Tab, Escape, Enter and optional F2 search/F4 review with visible hints. Never bind a global key to final posting.

**Motion.** Preserve Pressable's reduced-motion branch. Use 90 ms press, 160 ms cart change, 220 ms sheet. Remove displacement when animations are disabled. Announce quantity once and restore focus after close. No gesture-only operations. Optional Android success haptic only after commit. Delay skeletons until 250 ms, reserve final height, stop shimmer under reduced motion. P3, after profiling.

## Frontend and performance evidence

[Stored Windows run](release/performance-2026-12-26.json) at a4f738e-local, 2 branches, 10,000 products, 100,000 sales, 3 warmups. These figures predate the current dirty tree. P95 in milliseconds converted from microseconds, no fresh release profile.

|Operation|Historical p95|Proposed ceiling|Investigation before changing code|
|---|---:|---:|---|
|Rendered catalog open|285.95|250|Time route, first useful row and paint separately|
|POS Cubit start|7.74|10|Preserve initialization, avoid loading history eagerly|
|Catalog search|93.72|100|Trace typing to result separately, cancel stale results|
|Short report|91.77|100|Retain period key and bound refresh|
|Full report|218.99|200|Render active tab first and inspect query plan|

RSS after measurements 282.4 MiB, not peak memory or proof of a leak. Do not subtract independently sampled percentiles. [Fixture](../integration_test/performance_test.dart) uses 30 samples. Repeat on the same Windows host and a named physical Android device in profile mode. Capture 30 cold launches, 30 warm transitions, 60 seconds scrolling and 20 open/close cycles. Proposed cold-to-usable p95 ≤2 s, tap-to-feedback ≤100 ms, fewer than 1% missed frames at device refresh rate, retained RSS growth under 10% after settling. Record GPU and UI timings separately. Record APK and Windows release sizes per architecture and investigate growth above 5%. Audit Cairo weights and symbol subsetting in release before trimming. No evidence yet that image caching is a primary issue. Bound thumbnails if introduced.

[App](../lib/app/app.dart) combines locale/theme, router and session with feature Cubits, repositories and local Drift. Static scan of non-generated Dart paths containing presentation, core/ui or app/ found 28 BlocBuilder mentions, no BlocSelector, 33 ListView.separated and 4 ListView.builder, 425 EdgeInsets. and 264 AppSpacing. references. These are lexical signals, not rebuild counts. At [checkout](../lib/features/sales/presentation/dialogs/sale_checkout_dialog.dart) L92 and reports L606 trace state changes before splitting selectors by totals, lines and filters. Preserve one transaction and one authority for validation. Test delayed sync, retry, expired permission and duplicate submit. Home (~1,844 lines), POS (~1,472) and sale detail (~1,289) merit extraction by task after characterization tests. Avoid a new state library. Keep rounded money calculations, access checks and persistence outside presentation.

### Separate operator console

[Web Admin](../supabase/admin/index.html) and [Windows wrapper](../admin/windows/Program.cs) require separate verification. Source review only. Arabic dark console with wrapping tabs, 260 px grid minimum and dense tables. At 320 px with section and main padding test horizontal overflow and visible focus. Measure browser field p75 LCP ≤2.5 s, INP ≤200 ms and CLS ≤0.1 separately from native timing. No browser metrics collected.

|Area and source line|Risk and proposed test|Alternative / priority|
|---|---|---|
|Sign-in 83|Focus MFA after credentials, expired code retains identity only|Step page P1|
|Fleet 141|Show timestamp per KPI. Missing telemetry distinct from healthy|List P2|
|Plans 152|Preview dates and charges before submit. Retry once without duplicate|Review drawer P1|
|Merchants 167 and detail 208|Keep selected merchant persistent and retain filters on back|Split list P1|
|Cancel code 301|Confirm merchant and code suffix, Escape untouched|Dedicated confirmation P1|
|Messaging 324|Preview target count and message. Zero recipients cannot send|Review step P1|
|Support 356|Show expiry and redaction. Ended grants lose access|Timeline P1|
|Feature flags 376|Show effective level and inherited value. Resolve one conflicting fixture|Read-only preview P2|
|Audit 401|Sticky headings and keyboard-scroll table. Filters retain row context|Stacked records P2|

## Delivery and verification

S ≤1, M 2–3, L 4–6 engineer-days per isolated change. Shared work overlaps. One Flutter engineer plus design and QA review, excluding backend changes and distribution. Re-estimate after the first slice.

1. **P0 release gate.** No confirmed catastrophic UI defect in the sample. Stop rollout on duplicate posting, lost drafts with financial impact, leaked permissions, unrecoverable restore or inaccessible payment. Reproduce on isolated fixtures before any rollout.
2. **P1 quick wins, 3–5 days.** Freeze baseline, then semantic contrast, focus, payment labels and keypad fit. Test both themes and languages before migration.
3. **P1 structural, 8–12 days.** Shared shells, modal contracts and fields first, then merchant → POS → payment → receipt → return → close shift. Keep flags reversible. Compare posted rows, printed totals and approvals with existing tests.
4. **P1–P2 expansion, 12–20 days.** Inventory, purchases, parties, owner, staff, backup, reports and separate admin. Gate each family on register tests. Validate local versus synced copies, permission changes, no-network operation and failed restores.
5. **P2–P3, 5–8 days.** Profile, optimize proven hotspots, refine motion, repeat accessibility checks and rescore. Roll back presentation independently if frame, integrity or task gates regress.

Matrix for every row below — 320/360/412, 600, 799/800/801, 840, 1024 and 1366 logical widths, portrait/landscape, touch and keyboard, Arabic RTL and English LTR, 1/1.3/2× text, light/dark, motion disabled. Include empty, slow, failed, stale, success, denied and retry. Test cashier, supervisor, owner and operator separately. Add Flutter contrast, labeled and platform target guidelines, TalkBack, Narrator, VoiceOver for owner scope, web keyboard and 400% zoom. Require zero clipped critical labels, no invisible focus, no unauthorized action, no duplicate commit. Capture before/after with identical fixture and fonts, approve intentional golden differences, repeat profile and rescore with the same rubric. Approval is pending.

## Surface register

Each row is a design hypothesis and a proposed regression test. Links open the current implementation. The second table supplies observed structure, risk, alternative, dependency and effort for each row via its type.

|Surface|Type|Priority|Change|Acceptance|
|---|---|---|---|---|
|[database_recovery](../lib/app/database_recovery_screen.dart)|F|P1|Inspect file before replacement|Cancel preserves original|
|[merchant_home](../lib/app/screens/merchant_home_screen.dart)|H|P1|Promote sell and collect over faint groups|One action to sell at both widths|
|[splash](../lib/app/screens/splash_screen.dart)|H|P2|Name slow local check|Offline failure offers recovery|
|[camera_scanner](../lib/core/ui/camera_scanner_screen.dart)|F|P1|Offer manual entry on denial|Same cart on return|
|[loading_view](../lib/core/ui/loading_view.dart)|H|P2|Announce loading once|No repeated announcements|
|[activation](../lib/features/activation/presentation/screens/activation_screen.dart)|H|P1|Separate pasted code from private PIN|Invalid code retains device name only|
|[subscription_restricted](../lib/features/activation/presentation/screens/subscription_restricted_screen.dart)|H|P1|Distinguish expired from unreachable|Retry restored access without duplicate activation|
|[trial_signup_dialog](../lib/features/activation/presentation/screens/trial_signup_dialog.dart)|D|P2|Explain trial length before submit|Retry creates one request|
|[manager_override_dialog](../lib/features/auth/presentation/dialogs/manager_override_dialog.dart)|D|P1|Show amount and limit beside identity|Cancel posts nothing|
|[staff_switch_dialog](../lib/features/auth/presentation/dialogs/staff_switch_dialog.dart)|D|P1|Separate active user and target|Locked user sees no prior basket|
|[approval_audit](../lib/features/auth/presentation/screens/approval_audit_screen.dart)|L|P2|Split requester and approver|Trace exact reason to invoice|
|[policy_settings](../lib/features/auth/presentation/screens/policy_settings_screen.dart)|H|P1|Preview limit boundary|Preview agrees with actual permission|
|[staff_management](../lib/features/auth/presentation/screens/staff_management_screen.dart)|F|P1|Group by branch and status|Disabled user cannot resume|
|[backup_inspect_dialog](../lib/features/backup/presentation/dialogs/backup_inspect_dialog.dart)|D|P1|Show date and merchant before proceeding|Wrong merchant cannot continue|
|[restore_confirm_dialog](../lib/features/backup/presentation/dialogs/restore_confirm_dialog.dart)|D|P1|Name data being replaced|Escape cancels without write|
|[backup_recovery](../lib/features/backup/presentation/screens/backup_recovery_screen.dart)|F|P1|Separate export from restore|Corrupt copy offers safe exit|
|[expenses_list](../lib/features/expenses/presentation/screens/expenses_list_screen.dart)|L|P2|Pin period subtotal|Filtered sum matches scope|
|[expense_form](../lib/features/expenses/presentation/screens/expense_form_screen.dart)|F|P1|Put amount above optional notes|Save reachable over keyboard|
|[fabric_rolls](../lib/features/inventory/presentation/screens/fabric_rolls_screen.dart)|L|P2|Preview cut and remainder|Over-cut blocked before post|
|[inventory](../lib/features/inventory/presentation/screens/inventory_screen.dart)|L|P1|Keep branch beside stock|Scope and count refresh together|
|[slow_stock](../lib/features/inventory/domain/services/slow_stock.dart)|L|P2|Explain age window|Never sold differs from unavailable|
|[stock_count](../lib/features/inventory/presentation/screens/stock_count_screen.dart)|F|P1|Align counted and variance|Resize preserves draft|
|[daily_digest](../lib/features/owner/domain/services/daily_digest.dart)|L|P2|Date every cached summary|Offline shows snapshot time|
|[decision_inbox_view](../lib/features/owner/presentation/widgets/decision_inbox_view.dart)|L|P1|Show oldest pending with reason|Resolved request disappears once|
|[operation_review](../lib/features/owner/domain/services/operation_review.dart)|L|P1|Compare requested with permitted|Stale decision cannot post|
|[opportunities_view](../lib/features/owner/presentation/widgets/opportunities_view.dart)|L|P2|Distinguish estimate from revenue|Source window shown for every estimate|
|[owner_branches_view](../lib/features/owner/presentation/widgets/owner_branches_view.dart)|L|P1|Show timestamp per branch|Stale identifiable without color|
|[owner_pin_confirm_dialog](../lib/features/owner/presentation/widgets/owner_pin_confirm_dialog.dart)|D|P1|Repeat action above PIN|Wrong PIN never commits|
|[owner_pulse_view](../lib/features/owner/presentation/widgets/owner_pulse_view.dart)|H|P2|Link totals to exceptions|Every total has period and scope|
|[owner_shell](../lib/features/owner/presentation/widgets/owner_shell_screen.dart)|H|P1|Pin branch and freshness across tabs|Staff switch hides privileged panels|
|[cheques](../lib/features/parties/presentation/screens/cheques_screen.dart)|L|P1|Separate pending and cleared|Pending never presented as cash|
|[collection_followup](../lib/features/parties/domain/services/collection_followup.dart)|L|P2|Sort promises by date|Today and overdue disjoint|
|[customer_form](../lib/features/parties/presentation/screens/customer_form_screen.dart)|F|P2|Surface possible matches|Reuse customer without duplicate|
|[disbursement_voucher](../lib/features/parties/presentation/screens/disbursement_voucher_screen.dart)|F|P1|Explicit outgoing amount and payee|Double tap posts once|
|[parties_list](../lib/features/parties/presentation/screens/parties_list_screen.dart)|L|P1|Spell out debt direction|Role filter survives back|
|[party_detail](../lib/features/parties/presentation/screens/party_detail_screen.dart)|L|P1|Separate due from settled|Payment opens matching movement|
|[receipt_voucher](../lib/features/parties/presentation/screens/receipt_voucher_screen.dart)|F|P1|Review source and drawer|Read amount and party before posting|
|[supplier_form](../lib/features/parties/presentation/screens/supplier_form_screen.dart)|F|P2|Defer optional terms|Validation retains required fields|
|[products_list](../lib/features/products/presentation/screens/products_list_screen.dart)|L|P1|Show unit beside SKU|Same-name products distinguishable|
|[product_form](../lib/features/products/presentation/screens/product_form_screen.dart)|F|P1|Preview pack conversion|Invalid scale explained inline|
|[replacement_pricing](../lib/features/products/domain/services/replacement_pricing.dart)|F|P2|Align old and proposed values|Cancel changes zero prices|
|[purchases_list](../lib/features/purchases/presentation/screens/purchases_list_screen.dart)|L|P2|Pair local and supplier references|Both searchable within scope|
|[purchase_detail](../lib/features/purchases/presentation/screens/purchase_detail_screen.dart)|L|P2|Separate goods and payments|Due matches ledger|
|[purchase_form](../lib/features/purchases/presentation/screens/purchase_form_screen.dart)|F|P1|Preview base quantity|Unit switch recomputes without posting|
|[purchase_planner](../lib/features/purchases/domain/services/purchase_planner.dart)|L|P2|Explain demand window|Suggestion alone creates no purchase|
|[reports_dashboard](../lib/features/reports/presentation/screens/reports_dashboard_screen.dart)|H|P1|Preserve period across tabs|Scope persists across compatible views|
|[daily_closing_view](../lib/features/reports/presentation/widgets/daily_closing_view.dart)|L|P1|Show date and open shifts|Unclosed shift explicit|
|[debts_report_view](../lib/features/reports/presentation/widgets/debts_report_view.dart)|L|P1|Separate receivables from payables|Buckets reconcile to party|
|[inventory_report_view](../lib/features/reports/presentation/widgets/inventory_report_view.dart)|L|P1|Identify valuation basis|Unauthorized role sees no costs|
|[operations_report_view](../lib/features/reports/presentation/widgets/operations_report_view.dart)|L|P2|Group by operator and day|Drill-down restores row|
|[profit_loss_view](../lib/features/reports/presentation/widgets/profit_loss_view.dart)|L|P1|Explain deductions|Net matches selected period|
|[sales_profit_view](../lib/features/reports/presentation/widgets/sales_profit_view.dart)|L|P1|Break out reversals|Returned invoice reconciles|
|[exchange](../lib/features/returns/presentation/screens/exchange_screen.dart)|F|P1|Separate returned and outgoing items|Zero, charge and refund have distinct summaries|
|[returns_list](../lib/features/returns/presentation/screens/returns_list_screen.dart)|L|P2|Pair source invoice with return|One action to authorized original|
|[return_form](../lib/features/returns/presentation/screens/return_form_screen.dart)|F|P1|Show refundable remainder|Second return respects first|
|[historical_return_credit_dialog](../lib/features/returns/presentation/widgets/historical_return_credit_dialog.dart)|D|P1|Explain historical basis|No implied cash refund|
|[invoice_price_correction_dialog](../lib/features/returns/presentation/widgets/invoice_price_correction_dialog.dart)|D|P1|Show signed delta and reason|Original remains traceable|
|[sale_checkout_dialog](../lib/features/sales/presentation/dialogs/sale_checkout_dialog.dart)|D|P1|Replace clipped tabs with full labels|All methods legible at 320 and 200%|
|[pos](../lib/features/sales/presentation/screens/pos_screen.dart)|F|P1|Reserve cart space by content|Keyboard sale without lost scanner focus|
|[sales_list](../lib/features/sales/presentation/screens/sales_list_screen.dart)|L|P1|Pin invoice number and status|Back restores filter and scroll|
|[sale_detail](../lib/features/sales/presentation/screens/sale_detail_screen.dart)|L|P1|Separate corrections from reprint|Original and changes visible independently|
|[thermal_printer_settings_dialog](../lib/features/sales/presentation/screens/thermal_printer_settings_dialog.dart)|D|P2|Add printable sample|Failure retries without repost|
|[missed_demand_dialog](../lib/features/sales/presentation/widgets/missed_demand_dialog.dart)|D|P2|Retain unmatched query|Save never changes stock|
|[missed_demand](../lib/features/sales/domain/services/missed_demand.dart)|L|P2|Group requests by item|Unfulfilled distinct from ordered|
|[merchant_settings](../lib/features/settings/domain/models/merchant_settings.dart)|H|P2|Group appearance, hardware and permissions|Language and printer within two choices|
|[cash_shift](../lib/features/shifts/domain/models/cash_shift.dart)|F|P1|Compare counted versus expected|Surplus and shortage announced distinctly|
|[money_transfer_dialog](../lib/features/parties/presentation/screens/dialogs/money_transfer_dialog.dart)|D|P1|Label both endpoints|Same account rejected|
|[payment_collection_dialog](../lib/features/parties/presentation/screens/dialogs/payment_collection_dialog.dart)|D|P1|Show allocation and remainder|Allocated total reconciles|
|[payment_schedule_dialog](../lib/features/parties/presentation/screens/dialogs/payment_schedule_dialog.dart)|D|P2|Preview dated installments|Rounded rows sum exactly|

|Type|Current structure and risk to verify|Preferred approach and benefit|Alternative|Dependency and effort per surface|
|---|---|---|---|---|
|H|Entry or context change can bury next action|Prioritize one action and preserve scope, reuse controller|Guided steps for activation|Shell, M–L|
|F|Editing or committing data can lose focus or draft|Stable summary and local field rebuilds reduce corrections|Full review step for irreversible commits|Forms and authorization, M–L|
|L|Reading lists or summaries can obscure scope|Keep context and lazy rows to reduce repeated work|Detail route on compact, split pane on wide|Read model, M|
|D|Overlay competes with keyboard and parent state|Inset-aware body with fixed review, update only affected totals|Full page for long forms|Modal shell, S–M|

## Router and interaction index

[Router](../lib/app/app_router.dart) · line map includes redirects. Nested routes and modal call sites follow. Counts include conditional branches and helpers, not distinct journeys.

- 111 path: '/',
- 115 path: '/activation',
- 119 path: '/subscription-restricted',
- 123 path: '/home',
- 127 path: '/products',
- 136 path: '/products/new',
- 145 path: '/inventory',
- 154 path: '/parties',
- 163 path: '/parties/customers/new',
- 172 path: '/parties/suppliers/new',
- 181 path: '/parties/customers/:id',
- 186 path: '/parties/suppliers/:id',
- 191 path: '/cheques',
- 203 path: '/parties/details/:type/:id',
- 219 path: '/pos',
- 228 path: '/sales',
- 237 path: '/sales/:id',
- 248 path: '/purchases',
- 257 path: '/purchases/new',
- 266 path: '/purchases/:id',
- 277 path: '/receipts/new',
- 288 path: '/disbursements/new',
- 299 path: '/expenses',
- 318 path: '/expenses/new',
- 327 path: '/shifts',
- 336 path: '/returns',
- 345 path: '/returns/new',
- 357 path: '/exchanges/new',
- 366 path: '/staff',
- 385 path: '/staff/policies',
- 397 path: '/staff/audit',
- 416 path: '/reports',
- 425 path: '/backup',
- 434 path: '/settings',
- 443 path: '/owner',
- 447 path: '/owner/decisions',
- 451 path: '/owner/branches',

|Source|Call sites by line|
|---|---|
|[app_router](../lib/app/app_router.dart)|showDialog 573, .go 593, .go 601|
|[merchant_home](../lib/app/screens/merchant_home_screen.dart)|showModalBottomSheet 403, .go 449, showDialog 563, .push 743, .push 754, .push 763, .push 772, .push 781, .push 1036, .push 1060, .push 1245, .push 1251, showModalBottomSheet 1281, .push 1306, showModalBottomSheet 1317, .push 1341, .go 1362, .push 1483|
|[splash](../lib/app/screens/splash_screen.dart)|.go 42, .go 47|
|[line_tax_button](../lib/app/widgets/line_tax_button.dart)|showDialog 31|
|[camera_scanner](../lib/core/ui/camera_scanner_screen.dart)|MaterialPageRoute 10|
|[commercial_tools](../lib/features/commercial/presentation/commercial_tools.dart)|.push 33, MaterialPageRoute 34|
|[activation](../lib/features/activation/presentation/screens/activation_screen.dart)|showDialog 101, .go 223|
|[subscription_restricted](../lib/features/activation/presentation/screens/subscription_restricted_screen.dart)|showDialog 111, .push 183, .push 354|
|[staff_repository_impl](../lib/features/auth/data/repositories/staff_repository_impl.dart)|.go 453, .go 731|
|[staff_switch_dialog](../lib/features/auth/presentation/dialogs/staff_switch_dialog.dart)|showDialog 162|
|[staff_management](../lib/features/auth/presentation/screens/staff_management_screen.dart)|PopupMenuButton 222, showDialog 291, showDialog 311, showDialog 402|
|[active_staff_badge](../lib/features/auth/presentation/widgets/active_staff_badge.dart)|showDialog 164|
|[backup_deserializer](../lib/features/backup/data/services/backup_deserializer.dart)|.go 209, .go 211, .go 212, .go 213, .go 214, .go 215, .go 216, .go 217, .go 218, .go 219, .go 220, .go 221, .go 222, .go 223, .go 224, .go 225, .go 226, .go 227, .go 228, .go 229, .go 230, .go 231, .go 232, .go 233, .go 234, .go 235, .go 236, .go 237, .go 238, .go 239, .go 240, .go 241, .go 242, .go 243, .go 244, .go 245, .go 246, .go 247, .go 248, .go 249, .go 250, .go 251|
|[backup_recovery](../lib/features/backup/presentation/screens/backup_recovery_screen.dart)|.push 172, showDialog 185, showDialog 222, showDialog 388|
|[expense_repository_impl](../lib/features/expenses/data/repositories/expense_repository_impl.dart)|.go 382|
|[expenses_list](../lib/features/expenses/presentation/screens/expenses_list_screen.dart)|.push 101, .push 235, showDialog 357|
|[expense_form](../lib/features/expenses/presentation/screens/expense_form_screen.dart)|.push 111, showDialog 456|
|[stock_count_repository_impl](../lib/features/inventory/data/repositories/stock_count_repository_impl.dart)|.go 616|
|[fabric_rolls](../lib/features/inventory/presentation/screens/fabric_rolls_screen.dart)|showDialog 325|
|[inventory](../lib/features/inventory/presentation/screens/inventory_screen.dart)|.push 127, PopupMenuButton 357, showDialog 535, showDialog 611|
|[slow_stock](../lib/features/inventory/presentation/screens/slow_stock_screen.dart)|showDialog 114, showDialog 169, showDialog 202, showDialog 244, showDialog 427, showDialog 446|
|[stock_count](../lib/features/inventory/presentation/screens/stock_count_screen.dart)|showDialog 160|
|[roll_cut_picker](../lib/features/inventory/presentation/widgets/roll_cut_picker.dart)|showDialog 59|
|[app_mode_switcher](../lib/features/owner/presentation/widgets/app_mode_switcher.dart)|.go 41, .go 43|
|[daily_digest](../lib/features/owner/presentation/widgets/daily_digest_screen.dart)|showDialog 266|
|[decision_inbox_view](../lib/features/owner/presentation/widgets/decision_inbox_view.dart)|showDialog 65|
|[opportunities_view](../lib/features/owner/presentation/widgets/opportunities_view.dart)|.push 52, MaterialPageRoute 53|
|[owner_pin_confirm_dialog](../lib/features/owner/presentation/widgets/owner_pin_confirm_dialog.dart)|showDialog 13|
|[owner_shell](../lib/features/owner/presentation/widgets/owner_shell_screen.dart)|showDialog 263|
|[cheques](../lib/features/parties/presentation/screens/cheques_screen.dart)|showDialog 77|
|[collection_followup](../lib/features/parties/presentation/screens/collection_followup_screen.dart)|.push 168, MaterialPageRoute 169, showDatePicker 422|
|[parties_list](../lib/features/parties/presentation/screens/parties_list_screen.dart)|showDialog 92, .push 127, .push 160, .push 171, .push 300, PopupMenuButton 392, .push 397, .push 444, PopupMenuButton 536, .push 541, showDialog 589|
|[party_detail](../lib/features/parties/presentation/screens/party_detail_screen.dart)|showDialog 106, showDialog 128|
|[product_repository_impl](../lib/features/products/data/repositories/product_repository_impl.dart)|.go 582|
|[products_list](../lib/features/products/presentation/screens/products_list_screen.dart)|.push 70, .push 359|
|[replacement_pricing](../lib/features/products/presentation/screens/replacement_pricing_screen.dart)|showDialog 230|
|[purchases_list](../lib/features/purchases/presentation/screens/purchases_list_screen.dart)|.go 106, .push 113, .go 154, .go 170|
|[purchase_detail](../lib/features/purchases/presentation/screens/purchase_detail_screen.dart)|showDialog 104, .go 219, .go 239, showDialog 586, showDialog 851|
|[purchase_form](../lib/features/purchases/presentation/screens/purchase_form_screen.dart)|showDialog 76, .go 287|
|[purchase_planner](../lib/features/purchases/presentation/screens/purchase_planner_screen.dart)|showDialog 83|
|[reports_dashboard](../lib/features/reports/presentation/screens/reports_dashboard_screen.dart)|.push 153, showDialog 290, PopupMenuButton 550, showDialog 667|
|[operations_report_view](../lib/features/reports/presentation/widgets/operations_report_view.dart)|.push 38|
|[exchange](../lib/features/returns/presentation/screens/exchange_screen.dart)|showDialog 79, showModalBottomSheet 128|
|[returns_list](../lib/features/returns/presentation/screens/returns_list_screen.dart)|showModalBottomSheet 97, showDialog 230, showModalBottomSheet 332, .push 371, .push 404|
|[return_form](../lib/features/returns/presentation/screens/return_form_screen.dart)|showDialog 117|
|[invoice_notes_section](../lib/features/returns/presentation/widgets/invoice_notes_section.dart)|showDialog 117|
|[return_quantity_button](../lib/features/returns/presentation/widgets/return_quantity_button.dart)|showDialog 35|
|[pos](../lib/features/sales/presentation/screens/pos_screen.dart)|.push 203, showModalBottomSheet 584, showModalBottomSheet 1252, .push 1420, showDialog 1436|
|[sales_list](../lib/features/sales/presentation/screens/sales_list_screen.dart)|.push 96, .push 272|
|[sale_detail](../lib/features/sales/presentation/screens/sale_detail_screen.dart)|showDialog 119, showDialog 270, PopupMenuButton 339, .push 1047, .push 1060, showDialog 1111, showDialog 1144|
|[missed_demand](../lib/features/sales/presentation/widgets/missed_demand_screen.dart)|showDialog 90, showDialog 149, showDialog 171|
|[cash_shift](../lib/features/shifts/presentation/screens/cash_shift_screen.dart)|showDialog 542, showDialog 577|
|[sync_repository_impl](../lib/features/sync/data/repositories/sync_repository_impl.dart)|.go 1236, .go 1575, .go 1958|
|[sync_status_badge](../lib/features/sync/presentation/widgets/sync_status_badge.dart)|showModalBottomSheet 136|
|[payment_schedule_dialog](../lib/features/parties/presentation/screens/dialogs/payment_schedule_dialog.dart)|showDatePicker 202|
