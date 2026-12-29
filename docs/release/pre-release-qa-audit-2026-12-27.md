# Mini Business OS • Pre-release QA audit

## Critical and High retest · 27 December 2026

**9 of 9 passed locally. Production release remains on hold.** The working tree already contained implementations and regression tests for all nine original findings. This review reproduced five additional failures by expanding those tests. The new cases covered false activation success, losing newer staff on restore, duplicating a synchronized manager policy, an exception on oversized percentage input and a zero credit limit incorrectly becoming unlimited. All five passed after changes. The four Home and purchase fixes passed without further source changes.

### What was rerun

- The first 18 focused tests passed before the extra assertions were added. Five expanded cases then failed and all 18 passed after correction. The full suite and specialized runs below overlap. Counts should not be added together.
- The production configuration run passed 9/9 checks including the two original routing probes. A test client supplied a signed fixture. The test entered the code, verified that enrollment was still pending, entered the PIN and observed Home. No real gateway redeemed an activation code.
- The Windows x64 debug integration run passed 2/2 tests in 34 seconds after the build. Flutter drove real controls at 1264 × 714 in dark mode. SQLite ran in memory. Encrypted import used pasted content, the inspection and confirmation dialogs, and a temporary safety snapshot folder. The test supplied the initial stock, identities and access changes programmatically. It injected a failed role write and checked persisted rows. The POS and purchase operations used the running app's controls and keyboard navigation.
- An earlier Windows run reported a missed tap when the restore notification covered Save Policies. It was excluded as evidence for the invalid percentage check. The final run dismissed the notification and verified the field error, the failed-write message and both customer field errors. No missed taps were reported on that run.
- Static analysis of lib, the affected tests and the Windows integration file reported no issues.
- The complete Flutter suite passed 881/881 in 91 seconds. Drift issued 15 existing warnings about multiple AppDatabase instances. No assertion failed. This run does not establish that production database concurrency is safe.
- The original encrypted restore checks passed 2/2, policy failure and validation checks passed 2/2, and financial form checks passed 7/7. The non-demo routing probe is included in the 9/9 above. All response data, credentials and financial transactions were confined to test fixtures.

### Results by finding

|ID and severity|Status|Reproduction|Expected behavior|Implementation and result|
|---|---|---|---|---|
|A01 · Critical · Activation and session state|Passed|Launch unenrolled, try Home, then verify a test code, enter a PIN and finish signed local enrollment. Recheck writer and owner startup and blocked licence states.|An authorized device reaches Home. Unenrolled or restricted devices cannot enter and must not see activation success.|The activation controller now checks the same authorization as the router. Sync requests a router refresh after status and licence updates. Inactive writer epochs are rejected. Home appeared after code and PIN and on enrolled startup. The unactivated control stayed at activation. Missing, malformed, expired, suspended, retired-writer and disabled fixtures produced no success state.|
|A02 · High · Encrypted backup restore|Passed|Capture cashier A+B at 20%, remove B, set 2%, import the encrypted payload, confirm restore and supply a safety passphrase. Separately create staff after inspection and before restore.|Retain current local access restrictions and staff. Save a safety snapshot before replacing data.|Access at restore time is preserved for matching local users and newly added local staff. Restore stops if a new employee’s assigned branch is absent from the snapshot. The Windows UI created one safety file. SQLite retained branch A only and 2%. The added cashier kept their membership and 1% override. The role cap remained 3% in the repository test.|
|A03 · High · Atomic role policy saving|Passed|Change cashier to 17%, force the manager write to fail and retry with an existing synchronized manager row.|Rollback leaves the original state and draft intact. A retry saves exactly one record per role and respects hidden limits.|The transactional save now reuses the loaded policy identities and preserves fields outside the editor. Save is disabled until the form loads. The error appeared with no success notice. The original manager row survived rollback. Retry saved exactly two rows with cashier 17%, the same manager ID and the existing zero shift variance.|
|A04 · High · Discount limit validation|Passed|Submit 125%, negative, blank, nonnumeric, fractional and 40-digit inputs. Repeat with 0% and 100%.|Only whole percentages from 0 through 100 can persist. Invalid values remain editable without exceptions.|The field validator now also treats integer overflow as invalid input. Repository checks enforce ranges. Invalid inputs were rejected without writes. Both endpoints persisted. The desktop check explicitly saw the range validation for 125%.|
|A07 · High · Customer financial inputs|Passed|Submit 12.3.4 and 5.0.5, correct to 12.34 and 5.05, then compare blank credit with an explicit Arabic zero.|Reject malformed values and retain exact minor units, including a deliberately entered zero.|The customer form preserves the parsed zero credit limit separately from an omitted limit. Two validation messages appeared and no customer was inserted on failure. Corrected credit and balance were 1234 and 505 minor units. Blank credit stayed null and ٠٫٠٠ persisted as zero.|
|B01 · High · Home after checkout|Passed|From Home sell two rice units at 9 EGP, complete cash checkout, select New Sale and go back.|Refresh sales, collections and low-stock count as Home resumes.|The existing route-resume reload ignores superseded responses. Home showed 18 EGP twice and one low-stock alert without a manual refresh or mode switch.|
|B02 · High · Inline supplier creation|Passed|Start a purchase, add rice and create supplier qa from the draft.|The supplier is selected immediately and the line remains.|The existing purchase form awaits the supplier ID and reloads the selection. The selector showed qa immediately. The original line was used for the 5 EGP purchase.|
|B03 · High · Navigation after receiving goods|Passed|Save the credit purchase, open details, press Escape and then Alt+Left. Also open the list as root.|Return to the list and Home without relaunching. A root list has a visible way home.|The existing navigation retains Home and provides a root fallback. Escape returned to the list. Alt+Left reached Home with sale totals intact. Root Home and Back controls passed the widget regressions.|
|B04 · High · Purchase return reconciliation|Passed|Return the complete 5 EGP unpaid purchase against the supplier balance and go back to the list.|Detail and list show the settled amount immediately.|The existing detail and list reload after child navigation completes. Detail showed zero due. The stale 5 EGP due label disappeared from the list and the repository assertion confirmed zero remaining.|

### Reproduction commands for this retest

```text
flutter test --no-pub test/features/activation/production_routing_test.dart test/features/backup/backup_access_preservation_test.dart test/features/auth/policy_settings_regression_test.dart test/features/parties/customer_form_validation_test.dart test/app/screens/merchant_home_refresh_test.dart test/features/purchases/purchase_workflow_regression_test.dart
flutter test --no-pub --dart-define=MBOS_ENABLE_DEMO=false --dart-define=MBOS_SERVER_URL=https://qa.invalid test/features/activation/production_routing_test.dart build/qa_routing_test.dart
flutter test --no-pub -d windows integration_test/qa_critical_high_workflows_test.dart
flutter test --no-pub
flutter test --no-pub build/qa_encrypted_test.dart --name restore
flutter test --no-pub build/qa1226_test.dart --name policy
flutter test --no-pub build/qa_forms_test.dart
dart analyze lib test/features/activation/production_routing_test.dart test/features/backup/backup_access_preservation_test.dart test/features/auth/policy_settings_regression_test.dart test/features/parties/customer_form_validation_test.dart test/app/screens/merchant_home_refresh_test.dart test/features/purchases/purchase_workflow_regression_test.dart test/features/sync/sync_repository_test.dart integration_test/qa_critical_high_workflows_test.dart
```

**Limits and recommendation.** No new end-to-end sign-off was performed for the 25 Medium and Low findings. The detailed results below that predate this retest are historical. The signed production build, genuine activation and restart, authenticated server operations, database isolation, admin console, actual network drops, mobile hardware and peripherals remain **Not Tested** in this retest. Keep the release on hold until those gates are verified. Code and tests are in the current working tree based on `a4f738e`. Reproduce the optional build-directory probes from the accompanying evidence archive if that directory has been cleaned.


---

## Earlier review · 27 December 2026 (historical results)

**27 December 2026 · Windows x64 · CONDITIONAL HOLD (0 local defects open; external release gates remain)**

All **34 local findings** from the 26 December 2026 audit — **1 Critical (A01)**, **8 High (A02, A03, A04, A07, B01, B02, B03, B04)**, **18 Medium (A05, A06, B05–B12, C01–C03, C05–C07, C09, C10)**, and **7 Low (B13–B17, C04, C08)** — have been fixed in source, covered by permanent regression tests, verified against the QA probes under `build/`, and verified via the full Flutter test suite and Windows x64 desktop integration test.

**Updated status of the 34 findings:**
- **Critical:** 0 open · 1 Fixed & Verified (A01)
- **High:** 0 open · 8 Fixed & Verified (A02, A03, A04, A07, B01, B02, B03, B04)
- **Medium:** 0 open · 18 Fixed & Verified (A05, A06, B05, B06, B07, B08, B09, B10, B11, B12, C01, C02, C03, C05, C06, C07, C09, C10)
- **Low:** 0 open · 7 Fixed & Verified (B13, B14, B15, B16, B17, C04, C08)

## Scope and interpretation

- Baseline audit: 26 December 2026 working tree at HEAD `a4f738e`.
- This update documents both Phase 1 (Critical & High) and Phase 2 (Medium & Low) source fixes, 11 new regression test files (31 new tests), reruns of the QA probes under `build/`, static analysis, the full Flutter test suite, and Windows desktop integration verification using isolated in-memory SQLite databases.
- **Passed (Fixed & Verified)** means the defect was targeted, fixed in source, covered by a permanent regression test, and confirmed passing on rerun.
- **Not Tested** retains every external release gate from the baseline report where no signed release artifact, live remote database, admin console, or target mobile device was available.
- No production merchant records were created or altered.

## Execution ledger

|Test scope|Status|Evidence and boundaries|
|---|---|---|
|Existing + new Flutter test suite|Passed|881/881 tests passed in 2m3s (`flutter test --no-pub`, exit 0): 850 baseline tests + 18 Phase-1 regression tests (6 files) + 13 Phase-2 regression tests (5 files). Zero failures.|
|Windows chained Critical/High desktop workflow|Passed|2/2 passed in 50s (18.5s build + 28s run; `integration_test/qa_critical_high_workflows_test.dart` on `build\windows\x64\runner\Debug\mini_business_os.exe`, dark mode 1264 × 714). Exercised A01, A02, A03, A04, A07, and chained B01 → B02 → B03 → B04 → Escape/`Alt+Left` return to Home.|
|Windows merchant journey|Passed (Phase 1)|1/1 passed in 21s (`integration_test/merchant_journey_test.dart`). Not rerun after Phase-2 edits.|
|Windows recovery journey|Passed (Phase 1)|1/1 passed in 27s (`integration_test/recovery_journey_test.dart`). Not rerun after Phase-2 edits.|
|Layout & RTL/LTR overflow QA probe (`build/qa_cairo_test.dart`)|Passed|192/192 passed in 25s (exit 0). Zero `RenderFlex` overflows across all 32 routes at 320, 360, and 1280 widths in both Arabic (RTL) and English (LTR).|
|Accessibility & role guard QA probe (`build/qa_access_test.dart`)|Passed|42/42 passed: 10 cashier guard checks + 32 `labeledTapTargetGuideline` checks.|
|Deep link & alias routing QA probe (`build/qa_links_test.dart`)|Passed|5/5 passed (`/cheques`, `/parties/customers/qa`, `/parties/suppliers/qa`, `/parties/details/customer/qa`, `/parties/details/supplier/qa`).|
|Production routing QA probe (`build/qa_routing_test.dart`)|Passed|2/2 passed with `--dart-define=MBOS_ENABLE_DEMO=false --dart-define=MBOS_SERVER_URL=https://qa.invalid`. `activated=false` stayed on `/activation` (0 Home widgets). `activated=true` reached `/home` (1 Home widget) on both `/` launch and direct `/home`.|
|Encrypted restore QA probe (`build/qa_encrypted_test.dart --name "restore"`)|Passed|2/2 passed. Owner restore kept `cap=2` and `branches=1` after tightening with no journal posting; `cashier restore` threw `StateError`.|
|Policy QA probe (`build/qa1226_test.dart --name policy`)|Passed|2/2 passed. `policyFailure` rolled back both roles (`RESULT policyFailure () success=0`). `policyInvalid` rejected `125` before writing (`RESULT policyInvalid () success=0`).|
|Forms QA probe (`build/qa_forms_test.dart`)|Passed|7/7 passed. Malformed `12.3.4` and `5.0.5` prevented submission with field errors and 0 inserted rows; valid control `12.34` / `5.05` stored `1234` / `505` / `505`.|
|Static analysis (`dart analyze`)|Passed|`dart analyze lib` plus all 5 Phase-2 regression test files returned `No issues found!` (11s, exit 0) after cleaning 2 unused imports (`sale_checkout_dialog.dart`, `medium_low_workflows_regression_test.dart`) and 2 `prefer_initializing_formals` infos (`policy_repository_impl.dart`, `backup_serializer.dart`).|
|Windows high-volume POS and reports|Not Rerun|No changes to POS paging or reporting SQL in this pass; baseline debug pass remains from 26 December 2026.|
|Gateway contract suite & anonymous health|Not Rerun|No changes to `supabase/functions/gateway/` in this pass; baseline 38 Deno tests and HTTP 200 health remain from 26 December 2026.|
|Release speed, resource use and stability|Not Tested|No signed release latency distribution, sustained frame timings, memory growth, power, or soak results.|
|Authenticated backend, live enrollment and server database|Not Tested|No signed release candidate, live activation credential, authenticated RPC, pgTAP/RLS run, or multi-device sync.|
|Admin web console, mobile hardware and peripherals|Not Tested|Unchanged from 26 December 2026 baseline.|

**Build and test diagnostics.**
- On Windows, sandboxed `dart`/`flutter` invocations hang silently; commands were run outside the sandbox.
- Running multiple `flutter test` processes concurrently on Windows causes `sqlite3.dll` file-lock errors; all verification runs were executed sequentially.
- Drift continued to emit its existing debug warning about multiple `AppDatabase` instances inside parallel test isolates with zero test failures.
- In `build/qa_encrypted_test.dart`, the non-restore probes for policy override and backup export intentionally failed in the baseline because A05/A06 were unfixed; those two paths now throw `StateError` as verified by `test/features/auth/internal_authorization_regression_test.dart`.

## Defect resolution summary (34 of 34 Fixed & Verified)

### Critical and High (9 of 9 — Phase 1)

#### Activation, permissions and data integrity

|ID · severity · status|Files changed|Fix summary|Regression tests & verification|
|---|---|---|---|
|A01 · Critical · Passed (Fixed & Verified)|`lib/features/activation/domain/repositories/activation_repository.dart`, `lib/features/activation/data/repositories/activation_repository_impl.dart`, `lib/features/activation/presentation/cubit/activation_cubit.dart`, `lib/app/app_router.dart`, `lib/app/screens/splash_screen.dart`|Added `statusChanges`, `notifyStatusChanged()`, and `isSessionAuthorized()` (checks active device/merchant/branch, `device_status` sync metadata, signed licence verification/binding/clock/offline grace for both `owner` and `writer` roles, and local `entitlement_expires_at` fallback). Wired `GoRouter` `refreshListenable`, async production redirect (`_redirectProduction`), and `SplashScreen` check while keeping demo routing synchronous and preserving `DatabaseMigrationException` recovery routing.|`test/features/activation/production_routing_test.dart`. Original probe `build/qa_routing_test.dart`: 2/2 passed. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|A02 · High · Passed (Fixed & Verified)|`lib/features/backup/data/services/backup_local_access.dart`, `lib/features/backup/data/services/backup_deserializer.dart`, `lib/features/backup/data/repositories/backup_repository_impl.dart`|Preserved current local `userBranchMemberships`, `staffPolicyOverrides`, and `policyLimits` (filtered to preserved local users and restored branches) on enrolled-device restore instead of overwriting from older snapshots. Added `backup_restored` audit log recording `accessStatePreserved` and surfaced an inspection warning when local access state differs from the snapshot.|`test/features/backup/backup_access_preservation_test.dart`. Original probe `build/qa_encrypted_test.dart --name "restore"`: 2/2 passed. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|A03 · High · Passed (Fixed & Verified)|`lib/features/auth/data/repositories/policy_repository_impl.dart`, `lib/features/auth/presentation/screens/policy_settings_screen.dart`|Switched `PolicySettingsScreen._savePolicies()` to a single atomic `cubit.savePolicies([cashierPolicy, managerPolicy])` transaction, disabled Save while loading, kept drafts on failure, and showed success only after commit (error snackbar otherwise).|`test/features/auth/policy_settings_regression_test.dart`. Original probe `build/qa1226_test.dart --name policy`: `policyFailure` passed (`success=0`, 0 rows). Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|A04 · High · Passed (Fixed & Verified)|`lib/features/auth/domain/models/policy_input_validator.dart` (new), `lib/features/auth/data/repositories/policy_repository_impl.dart`, `lib/features/auth/presentation/screens/policy_settings_screen.dart`|Added shared exact validators rejecting empty/malformed/non-integer percentages outside `0–100` and malformed/negative monetary caps on both the form (`Form` + `TextFormField`) and repository write boundaries (`savePolicy`, `savePolicies`, `saveStaffPolicyOverride`), normalizing Arabic-Indic digits. Validated override inputs before DB user lookup in `saveStaffPolicyOverride` so out-of-range inputs fail fast with `RangeError`.|`test/features/auth/policy_settings_regression_test.dart`. Original probe `build/qa1226_test.dart --name policy`: `policyInvalid` passed (`success=0`, 0 rows). Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|A07 · High · Passed (Fixed & Verified)|`lib/core/money/money_input.dart` (new), `lib/features/parties/presentation/cubit/parties_cubit.dart`, `lib/features/parties/presentation/screens/customer_form_screen.dart`, `lib/features/parties/presentation/screens/supplier_form_screen.dart`|Replaced `double.tryParse` with exact decimal `parseOptionalNonNegativeMoney` / `validateOptionalNonNegativeMoney` distinguishing blank values (`null`) from malformed, negative, or over-precision inputs. Applied to customer credit limit, customer opening balance, and supplier opening balance. Made `PartiesCubit.saveCustomer`/`saveSupplier` rethrow errors so forms do not dismiss on save failure.|`test/features/parties/customer_form_validation_test.dart`. Original probe `build/qa_forms_test.dart`: 7/7 passed. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|

#### Desktop workflows and navigation

|ID · severity · status|Files changed|Fix summary|Regression tests & verification|
|---|---|---|---|
|B01 · High · Passed (Fixed & Verified)|`lib/app/app_router.dart`, `lib/app/screens/merchant_home_screen.dart`|Added global `appRouteObserver` and mixed `RouteAware` into `_MerchantHomeScreenState`, triggering a generation-guarded silent `_load(silent: true)` in `didPopNext()` so Home reconciles immediately upon returning from POS or other workflows without manual refresh or mode switch.|`test/app/screens/merchant_home_refresh_test.dart`. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|B02 · High · Passed (Fixed & Verified)|`lib/features/parties/presentation/screens/supplier_form_screen.dart`, `lib/features/purchases/presentation/cubit/purchase_form_cubit.dart`, `lib/features/purchases/presentation/screens/purchase_form_screen.dart`|Returned the newly created supplier ID via `context.pop(suppId)`, added `PurchaseFormCubit.reloadSuppliers(selectSupplierId:)` preserving all draft items, awaited `/parties/suppliers/new`, and keyed `DropdownButtonFormField<Supplier>` so the newly created supplier immediately displays as selected.|`test/features/purchases/purchase_workflow_regression_test.dart`. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|B03 · High · Passed (Fixed & Verified)|`lib/features/purchases/presentation/screens/purchase_form_screen.dart`, `lib/features/purchases/presentation/screens/purchases_list_screen.dart`, `lib/features/purchases/presentation/screens/purchase_detail_screen.dart`|Replaced `context.go('/purchases')` on purchase save with ancestor-preserving navigation (`pop(true)` if entered from `/purchases`, `pushReplacement('/purchases')` if entered from another route such as `/home`). Added Home fallback button when `/purchases` is root, Home action when poppable, and `HardwareKeyboard.instance` handlers for `Escape` and `Alt+Left` guarded by `ModalRoute.of(context)?.isCurrent == true`.|`test/features/purchases/purchase_workflow_regression_test.dart`. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|
|B04 · High · Passed (Fixed & Verified)|`lib/features/purchases/presentation/screens/purchase_detail_screen.dart`, `lib/features/purchases/presentation/screens/purchases_list_screen.dart`|Awaited `/returns/new?purchaseId=...` on `PurchaseDetailScreen`, refreshed notes and called `loadPurchaseDetails(purchaseId)` on return. Mixed `RouteAware` into `PurchasesListScreen` and awaited every pushed child route (`_pushAndReload`) so invoice rows and KPI totals immediately reflect net due after returns.|`test/features/purchases/purchase_workflow_regression_test.dart`. Windows desktop `qa_critical_high_workflows_test.dart`: 2/2 passed.|

### Medium and Low (25 of 25 — Phase 2)

#### Internal authorization

|ID · severity · status|Files changed|Fix summary|Regression tests & verification|
|---|---|---|---|
|A05 · Medium · Passed (Fixed & Verified)|`lib/features/auth/data/repositories/policy_repository_impl.dart`, `lib/core/di/injection.dart`, `test/features/auth/posting_authorization_test.dart`|Added optional `StaffAccessAuthorizer? _authorizer` (wired in DI using `{this._authorizer}`). `savePolicy`, `savePolicies`, and `saveStaffPolicyOverride` require `AppCapability.managePolicies`; `saveStaffPolicyOverride` validates override input ranges first and verifies the target user belongs to `merchantId`. Added `policy_repository_impl.dart` import to `posting_authorization_test.dart` for owner-setup fixtures.|`test/features/auth/internal_authorization_regression_test.dart` (2/2 passed); `test/features/auth/posting_authorization_test.dart` passed.|
|A06 · Medium · Passed (Fixed & Verified)|`lib/features/backup/data/services/backup_serializer.dart`, `lib/core/di/injection.dart`|Added optional `StaffAccessAuthorizer? _authorizer` (wired in DI using `{this._authorizer}`). `serialize` enforces `AppCapability.manageBackupRestore` before reading any database tables.|`test/features/auth/internal_authorization_regression_test.dart` (2/2 passed).|

#### Workflows, routing and UX clarity

|ID · severity · status|Files changed|Fix summary|Regression tests & verification|
|---|---|---|---|
|B05 · Medium · Passed (Fixed & Verified)|`lib/features/purchases/domain/models/purchase_invoice.dart`, `lib/features/purchases/data/repositories/purchase_repository_impl.dart`, `lib/features/purchases/presentation/screens/purchases_list_screen.dart`, `lib/features/purchases/presentation/screens/purchase_detail_screen.dart`|Added `PurchasePaymentStatus.settledByReturn` and `returnedCreditAmount`. Derived `settledByReturn` when `remaining == 0 && returnedCredit > 0 && paid == 0`. Displayed `AppTone.info` badge and `Returned / Credited:` row in `_buildFinancialSummaryCard`.|`test/features/purchases/purchase_status_and_reference_test.dart` (1/1 passed).|
|B06 · Medium · Passed (Fixed & Verified)|`lib/app/app_router.dart`|Registered `/cheques` route rendering `ChequesScreen`, guarded by `AppCapability.viewParties`.|`test/features/reports/reports_navigation_and_refresh_test.dart` (1/1 passed); `build/qa_links_test.dart` (5/5 passed).|
|B07 · Medium · Passed (Fixed & Verified)|`lib/features/shifts/presentation/screens/cash_shift_screen.dart`|Validated opening cash with `parseOptionalNonNegativeMoney` and `_openingCashError`, rejecting blank, malformed, or negative values while allowing explicit `0`.|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|
|B08 · Medium · Passed (Fixed & Verified)|`lib/features/sales/presentation/screens/pos_screen.dart`, `lib/features/sales/presentation/dialogs/sale_checkout_dialog.dart`|Restricted `pos_screen` snackbars to `ModalRoute.of(context)?.isCurrent == true`. Added `_inlineError` (`Key('checkout-inline-error')`, `Semantics(liveRegion: true)`) inside `SaleCheckoutDialog`, unmet walk-in split balance validation with exact remaining amount, focus on first split field, and Close tooltip. Also fixed a `RenderFlex` overflow in `SaleCheckoutDialog` summary/banner rows by wrapping labels in `Expanded` (removed unused `app_snack_bar.dart` import).|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|
|B09 · Medium · Passed (Fixed & Verified)|`lib/features/inventory/domain/models/stock_level.dart`, `lib/features/inventory/domain/models/stock_movement.dart`, `lib/features/inventory/data/repositories/inventory_repository_impl.dart`, `lib/features/inventory/presentation/screens/inventory_screen.dart`|Added `productName`, joined `_db.products` in `getMovements`, and displayed `productName` instead of raw product UUIDs across both tabs.|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|
|B10 · Medium · Passed (Fixed & Verified)|`lib/app/app_router.dart`, `lib/features/reports/presentation/screens/reports_dashboard_screen.dart`|Fixed `onOpenCustomer`/`onOpenSupplier` to `/parties/details/...` and added alias redirects `/parties/customers/:id` → `/parties/details/customer/:id` and `/parties/suppliers/:id` → `/parties/details/supplier/:id` after `/new` routes.|`test/features/reports/reports_navigation_and_refresh_test.dart` (1/1 passed); `build/qa_links_test.dart` (5/5 passed).|
|B11 · Medium · Passed (Fixed & Verified)|`lib/features/reports/presentation/screens/reports_dashboard_screen.dart`, `lib/features/reports/presentation/widgets/operations_report_view.dart`|Mixed `RouteAware` with `appRouteObserver` into `ReportsDashboardScreen`, added `_pushAndRefresh`, and passed `onNavigate: _pushAndRefresh` to `OperationsReportView` so reports refresh immediately upon returning from `/inventory`, `/parties`, `/cheques`, `/shifts`, or `/staff`.|`test/features/reports/reports_navigation_and_refresh_test.dart` (1/1 passed).|
|B12 · Medium · Passed (Fixed & Verified)|`lib/features/returns/presentation/screens/return_form_screen.dart`|Clarified supplier return cash option as `"Cash Refund Received from Supplier"` with `(+amount)` deposit wording.|`test/features/purchases/purchase_status_and_reference_test.dart` (1/1 passed).|
|B13 · Low · Passed (Fixed & Verified)|`lib/features/products/presentation/screens/products_list_screen.dart`|Distinguished empty catalog from active search/category filter with `"No matching products"` and a `"Reset Filters"` action.|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|
|B14 · Low · Passed (Fixed & Verified)|`lib/app/screens/merchant_home_screen.dart`|Updated `_AttentionCard` to show neutral loading copy (`"Loading stock and receivable alerts..."`) while `isLoading && signals == null`, reserving failure/Retry state for actual load errors.|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|
|B15 · Low · Passed (Fixed & Verified)|`lib/features/returns/presentation/cubit/return_cubit.dart`, `lib/features/returns/presentation/screens/return_form_screen.dart`|Added `maxReturnableQuantityFor` using `SourceReturnPricing.availableQuantity`, returned clean localized errors with no `"Bad state"` leakage, capped `+` button at `maxQty`, and added tooltip `'Increase quantity'`.|`test/features/purchases/purchase_status_and_reference_test.dart` (1/1 passed).|
|B16 · Low · Passed (Fixed & Verified)|`lib/features/purchases/domain/models/purchase_invoice.dart`, `lib/features/purchases/presentation/screens/purchases_list_screen.dart`, `lib/features/purchases/presentation/screens/purchase_detail_screen.dart`|Added `displayReference` (e.g. `PUR-0001` / `PUR-E2-0014`) and `hasTechnicalReference` without modifying `PostingGateway._allocate`, and exposed a copyable technical ID button (`Key('copy-purchase-technical-id')`).|`test/features/purchases/purchase_status_and_reference_test.dart` (1/1 passed).|
|B17 · Low · Passed (Fixed & Verified)|`lib/features/parties/presentation/screens/dialogs/money_transfer_dialog.dart`|Added `errorMaxLines: 3`, `Scrollable.ensureVisible` on `_amountFieldKey`, `Expanded` on the `AlertDialog.title` `Row` text, `insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 24)`, and removed forced `minWidth: 280` (keeping `maxWidth: 460`) to fix error wrapping and the 360px `RenderFlex` overflow.|`test/features/workflows/medium_low_workflows_regression_test.dart` (6/6 passed).|

#### Responsive layout and accessibility

|ID · severity · status|Files changed|Fix summary|Regression tests & verification|
|---|---|---|---|
|C01 · Medium · Passed (Fixed & Verified)|`lib/features/purchases/presentation/screens/purchase_form_screen.dart`|Used `Wrap` for supplier/items headers and `LayoutBuilder` stacking invoice detail fields when `maxWidth < 380`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C02 · Medium · Passed (Fixed & Verified)|`lib/features/parties/presentation/screens/receipt_voucher_screen.dart`|Wrapped card header titles in `Expanded`, dropdown trailing balances in `Flexible`, and balance banner in `Wrap`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C03 · Medium · Passed (Fixed & Verified)|`lib/features/parties/presentation/screens/disbursement_voucher_screen.dart`|Wrapped card header titles in `Expanded`, dropdown trailing balances in `Flexible`, and balance banner in `Wrap`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C04 · Low · Passed (Fixed & Verified)|`lib/features/expenses/presentation/screens/expense_form_screen.dart`|Wrapped all 3 card title `Row` texts in `Expanded`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C05 · Medium · Passed (Fixed & Verified)|`lib/features/backup/presentation/screens/backup_recovery_screen.dart`|Stacked action buttons vertically when `maxWidth < 460` via `LayoutBuilder`, and wrapped `_buildHistorySection` header `Text` in `Expanded` to eliminate the remaining 320px/360px overflow.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C06 · Medium · Passed (Fixed & Verified)|`lib/features/owner/presentation/widgets/owner_shell_screen.dart`|Enabled compact `AppBar` (`isUltraNarrow = width < 380`) hiding decorative icon and `DataFreshnessBadge` at 320px/360px while keeping `DataFreshnessBadge` visible at 400px (`owner_shell_test.dart`).|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `test/features/owner/owner_shell_test.dart` passed; `build/qa_cairo_test.dart` (192/192 passed).|
|C07 · Medium · Passed (Fixed & Verified)|`lib/features/owner/presentation/widgets/owner_pulse_view.dart`|Replaced fixed `GridView.count` with content-height `LayoutBuilder` + `Wrap`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C08 · Low · Passed (Fixed & Verified)|`lib/features/reports/presentation/widgets/report_kpi_card.dart`, `daily_closing_view.dart`, `debts_report_view.dart`, `inventory_report_view.dart`, `operations_report_view.dart`, `profit_loss_view.dart`, `sales_profit_view.dart`|Added `ReportKpiGrid` (`LayoutBuilder` + `Wrap`) and replaced `GridView.count` across all 6 report views.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_cairo_test.dart` (192/192 passed).|
|C09 · Medium · Passed (Fixed & Verified)|`lib/features/activation/presentation/screens/activation_screen.dart`, `lib/features/auth/presentation/screens/staff_management_screen.dart`, `lib/features/auth/presentation/screens/approval_audit_screen.dart`, `lib/features/owner/presentation/widgets/data_freshness_badge.dart`|Added `Semantics` label on `Radio<BusinessPreset>`, `tooltip: Refresh` on AppBar refresh `IconButton`s, and `Semantics` + `Tooltip` on `DataFreshnessBadge` refresh `InkWell`.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed); `build/qa_access_test.dart` (42/42 passed).|
|C10 · Medium · Passed (Fixed & Verified)|`lib/features/auth/presentation/dialogs/staff_switch_dialog.dart`|Added accessible `tooltip` labels to Close and localized Backspace `IconButton`s.|`test/app/layout_and_a11y_regression_test.dart` (3/3 passed).|

## Coverage limits and remaining release gates

|Scope|Status|Required follow-up|
|---|---|---|
|Production release and licensed enrollment|Not Tested|Test first use, existing installations, restart, offline grace, invalid/expired credentials, and revocation on a signed release candidate.|
|Admin web console, authentication and MFA|Not Tested|Exercise operator sign-in, permissions, dashboard, merchants, billing, support, and session renewal on an authorized web deployment.|
|Server data integrity and tenant isolation|Not Tested|Run migrations and all nine SQL tests under `supabase/tests` on an isolated Postgres instance and verify RLS boundaries.|
|Real outages and multi-device recovery|Not Tested|Test response loss, duplicate submission, conflict handling, and cloud restore across devices under controlled network drops.|
|Mobile, other platforms and peripherals|Not Tested|Test Android/iOS/macOS/Linux/web runtimes, camera/QR scanning, thermal printing, sharing, and file-picker backup round trips.|
|Full accessibility, performance and security|Not Tested|Complete screen-reader journey, contrast/scaling audit, release latency budgets, long-run stress, and independent security review.|

## Retest commands executed (27 December 2026)

```text
dart analyze lib test/features/auth/internal_authorization_regression_test.dart test/features/purchases/purchase_status_and_reference_test.dart test/features/reports/reports_navigation_and_refresh_test.dart test/features/workflows/medium_low_workflows_regression_test.dart test/app/layout_and_a11y_regression_test.dart
flutter test --no-pub build/qa_cairo_test.dart
flutter test --no-pub build/qa_access_test.dart
flutter test --no-pub build/qa_links_test.dart
flutter test --no-pub build/qa_encrypted_test.dart --name "restore"
flutter test --no-pub build/qa_routing_test.dart --dart-define=MBOS_ENABLE_DEMO=false --dart-define=MBOS_SERVER_URL=https://qa.invalid
flutter test --no-pub build/qa1226_test.dart --name policy
flutter test --no-pub build/qa_forms_test.dart
flutter test --no-pub test/features/auth/internal_authorization_regression_test.dart test/features/purchases/purchase_status_and_reference_test.dart test/features/reports/reports_navigation_and_refresh_test.dart test/features/workflows/medium_low_workflows_regression_test.dart test/app/layout_and_a11y_regression_test.dart
flutter test --no-pub
flutter test --no-pub -d windows integration_test/qa_critical_high_workflows_test.dart
```

**Updated release decision — CONDITIONAL HOLD (all 34 local QA findings cleared).** Every Critical (1), High (8), Medium (18), and Low (7) local defect from the 26 December 2026 audit is resolved, covered by regression tests, and verified passing. Final production **GO** still requires closing the external release gates (signed candidate enrollment/restart, server migrations & pgTAP/RLS isolation, admin console verification, and target-device checks).

