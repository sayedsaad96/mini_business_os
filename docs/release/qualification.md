# Release qualification

Treat a signed build as a candidate. Approval depends on the applicable rows
below passing on the target platforms and the approved staging deployment.
Record the commit, app and schema versions, package hash, platform and device,
test date, result, and evidence link for each run. Use synthetic branch data.

## Candidate baseline A0 — 12 December 2026

The local A0 baseline is frozen at
`69c9e4686839056ad2e3511e5d8d67d1ccef3c80` on `release/v1-candidate`, with a
green Flutter CI run (`48985589287`) covering analyze, 676 tests, Windows and
Android builds, Deno gateway contracts, and pgTAP on both a clean database and
the 0005→0006 upgrade path.
It records the toolchain, Drift schema 33, Supabase migration head `0006`,
build identities, the 676-test Flutter run, the 11-case gateway contract, the
Windows staging-sentinel build, and the migration review in the
[A0 candidate record](candidate-a0-2026-12-12.md). This is not a release
approval: staging, signed packages, signing fingerprints, and device runs
remain in E1–E2.

## Sync protocol integrity A1 — 17 December 2026

A1 is recorded on `release/v1-candidate` at
`58ae3822fd0bb9289eb491c29c9f3738861de3df`, with green Flutter CI run
`49912641829`. The run covers analyze and 689 tests, the Windows build and
qualification journeys, the Android debug build, Deno type checks and 14
gateway contract tests, and pgTAP on both a clean database (migrations
0001–0007) and the 0006→0007 upgrade path. The local run on the same commit
also passed `flutter analyze --no-pub`, `flutter test --no-pub`, Deno check and
the 14 gateway contract tests.

The schema head is now `0007_sync_protocol_integrity.sql`; Drift remains at
schema 33. A1 adds:

- A shared canonical JSON and bundle fingerprint contract between Dart
  (`lib/core/posting/canonical_json.dart`) and Postgres
  (`sync.canonical_json` / `sync.bundle_hash`), including `BigInt` row values
  encoded as decimal strings. A fixed fixture hash is asserted on both sides.
- Strict version 2 bundle ingest in `sync.push_bundle`: identity and scope
  checks, canonical `payload_hash` verification, effect scope and transaction
  checks, duplicate acknowledgement by event identity, device sequence fencing
  per writer epoch, and durable rejection rows in `sync.push_rejections` for
  unsupported versions, hash mismatches, scope/transaction mismatches, gaps,
  sequence conflicts, retired epochs and invalid bundles.
- Sales posted through `PostingGateway` as version 2 `posting_bundle` outbox
  rows, with authorization still bound to the checkout cashier and device.
- Separate `control` and `posting` pull scopes and cursors (`sync_scope_v1`),
  with control decisions emitted by a trigger on `owner.decision_requests`.
  Posting pulls advance the posting cursor without replaying committed branch
  sales into local inventory, parties, cash, tax, numbering or outbox.
- Client handling for permanent server rejections, retryable gaps, >200-event
  pagination and per-scope cursor persistence inside the local apply
  transaction.

Local pgTAP execution remains blocked by Docker `docker-vmm`, so the database
suite is evidenced by CI. Staging runs, signed packages, Android qualification
journeys and physical-device checks remain in E1–E2.

## Activation, writer identity and licences A2 — 18 December 2026

A2 is recorded on `release/v1-candidate` at
`ffd1d5e99ea4d19ec7e5579290ebc55580bd9599`, with green Flutter CI run
`50296325279`. The run covers analyze and 712 tests, the Windows build and
qualification journeys, the Android debug build, Deno type checks and 27
gateway contract tests, and pgTAP on both a clean database (migrations
0001–0008) and the 0007→0008 upgrade path. The local run on the same commit
also passed `flutter analyze --no-pub`, `flutter test --no-pub`, Deno check and
the 27 gateway contract tests. Local Supabase CLI execution remains blocked by
Docker `docker-vmm`; a local PGlite harness with stubbed pgcrypto checks
confirmed the four pgTAP files (10, 40, 18 and 45 assertions) and the 0007→0008
upgrade reconciliation.

The schema head is now `0008_activation_hardening.sql`; Drift remains at
schema 33. A2 adds:

- Forward-only migration `0008` separates `operational`, `owner_pairing`
  (`OWN-`) and `replacement` (`REP-`) activation codes with expiry, attempt
  limits, cancellation, one-time plaintext display and SHA-256-only storage
  (`code_last4` for operator lists). Redemption verifies the expected kind,
  is serialized per branch, rejects expired, cancelled, exhausted or
  scope-conflicting codes, records device-bound idempotency registrations that
  return the original response after a lost reply, and writes secret-free
  audit events.
- Device roles are split into `owner` and `writer`; an owner pairing rejects
  operational posting and a branch admits at most one active writer with a
  monotonically increasing, branch-scoped writer epoch. Replacement targets an
  active writer, retires the previous device and writer identity with history,
  and prevents silent reuse of retired epochs. Pre-existing overlapping active
  devices are reconciled under an audited record before unique constraints are
  enforced, and triggers plus SQL guards protect both direct writes and the
  redemption path.
- The gateway exposes role-aware device tokens and signed licence claims
  (`role`, `writer_id`, `writer_epoch`, `key_id`), verifies the active signing
  key from a keyring with rotation fallback, and adds operator endpoints to
  issue, list and cancel codes. The admin console issues typed codes with
  target devices and attempt limits, displays the secret and QR payload once,
  lists masked code status, and cancels issued codes.
- Flutter verifies licences against a public-key keyring
  (`MBOS_LICENCE_PUBLIC_KEYRING`/`MBOS_LICENCE_PUBLIC_KEY_ID`, falling back to
  `MBOS_LICENCE_PUBLIC_KEY`) and validates role, writer, merchant, branch,
  device, epoch, entitlement and clock/grace bindings. Production mode is
  pinned independently of stored licence data, demo credentials use a separate
  storage namespace, and a cleared license, missing verification key, owner
  device, expired grace or rolled-back clock restricts new postings while
  committed outbox delivery and restriction-safe recovery continue. Sync
  licence refresh rejects unsigned, wrong-device, wrong-branch, owner,
  regressed-epoch and writer-swap licences without discarding the stored valid
  licence or stopping queued deliveries.

## Reconnect order and revocation gate A3 — 24 December 2026

A3 is recorded on `release/v1-candidate` at
`428b90a7afdcccbc5d91ae4d2ca184faca65856b`, with green Flutter CI run
`51560305698`. The run covers analyze and 725 tests, the Windows build and
qualification journeys, the Android debug build, Deno type checks and 31
gateway contract tests, and pgTAP on both a clean database (migrations
0001–0009) and the 0008→0009 upgrade path. The local run on the same commit
also passed `flutter analyze --no-pub`, `flutter test --no-pub`, Deno check and
the 31 gateway contract tests. Local Supabase CLI execution remains blocked by
Docker `docker-vmm`; a local PGlite harness confirmed `0009` applies over
`0008` and the new `0005_control_and_recovery.test.sql` passes its 48
assertions.

The schema head is now `0009_control_plane_and_recovery.sql` and Drift is at
schema 34. A3 adds:

- Forward-only migration `0009` defines versioned staff members, explicit
  branch memberships, merchant policy state, role defaults and staff policy
  overrides. Triggers emit `user`, `user_membership` and `policy` control
  events on the existing control stream with `policy_version`, `disabled_at`,
  `is_active`, `branch_ids` and limits; new merchants are seeded at policy
  version 1.
- Trusted sync references (`sync.device_sync_refs`) track the last accepted
  bundle time, device sequence and policy version per device. Recovery intake
  updates only the last sync time and policy version, never the live sequence.
  `get_device_sync_status` reports device/epoch status, subscription validity
  and grace, policy version, trusted reference and whether recovery is allowed.
- Restricted `sync.recovery_bundles` and `sync.push_recovery_bundle` quarantine
  evidence from revoked devices or retired epochs without inserting live
  bundles, advancing writer sequences or mutating balances. Active writers are
  refused with `recovery_not_allowed`, malformed/forged/out-of-scope or
  conflicting event identities are rejected with durable evidence, and retries
  deduplicate by event identity.
- The gateway advertises `posting_bundles_v2`, `sync_scope_v1`,
  `device_status_v1`, `control_revocations_v1` and `recovery_intake_v1` on
  `/sync/health`; adds device-scoped `GET /sync/device-status`; adds
  writer-only bundle-validated `POST /sync/recovery` (owner is refused 403) and
  keeps owner tokens off `/sync/push`; serves `control` and `posting` delta
  scopes; and returns 410 on `/sync/licence` when the token no longer matches
  the live writer identity.
- Flutter reconnect follows the committed order: device/epoch status, control
  delta, licence refresh, outbox push, then posting pull. Only committed control
  pages advance the control cursor, with cursor and local apply in the same
  transaction; device, control, licence and posting pages are paged, validated
  and persisted in `sync_meta`.
- Employee revocations match `is_active=false` or `disabled_at` with
  `policy_version`, compare `disabled_at` against the trusted `last_sync_at` and
  `last_sequence`, and mark uncertain revocation windows with a note. Locking
  the employee session runs before new writes; committed offline transactions
  remain queued, flagged and visible to the owner with their evidence and time.
  `LocalPostingAuthorizer` refuses writes for disabled staff with the approved
  message while keeping authorized reads, and refuses untrusted authority
  (revoked/suspended device, recovery-only or retired epoch, expired entitlement
  or grace, rolled-back clock, stale server time). The locked session screen
  shows the approved revocation message with Lock Session and Switch User
  actions, and the sync status sheet shows `Needs Owner Review`, the revocation
  window evidence and its timestamp/note.
- Regression tests cover reconnect ordering and paged control/posting pulls,
  mid-page failure cursor preservation, orphaned device and retired-epoch
  recovery, uncertain and confirmed revocation windows, the approval message
  and locked-session actions, gateway contract routes and capabilities, and the
  0009 control/recovery SQL behaviour.

Staging runs, signed packages, Android/iOS identity evidence, physical-device
checks and owner/device journey qualification remain in E1–E2.

## Writer replacement and cloud restore reconciliation A4 — 25 December 2026

A4 adds forward-only migration `0010_writer_replacement_and_recovery.sql`
(schema head `0010`), pgTAP suite `0006_writer_replacement_and_recovery.test.sql`
(20 assertions), gateway routes, and Flutter restore reconciliation:

- `sync.writer_replacement_events` and `sync.recovery_imports` track every
  planned/emergency replacement and one-time approved quarantine import with
  actor, reason, original transaction provenance, and RLS denying direct
  `authenticated` access.
- `sync.replace_branch_writer` (backing legacy `owner.replace_writer`) locks
  the branch row, verifies closed shifts and acknowledged final sequence for
  planned swaps, requires a reason for emergency swaps, retires old epochs,
  devices and writer identities before creating replacements to satisfy `0008`
  unique indexes, and allocates a monotonic branch-scoped `writer_epoch`.
- `sync.get_branch_watermark`, `sync.list_recovery_bundles`, and
  `sync.import_recovery_bundle` expose server watermarks and one-time
  quarantine imports emitting `recovery_import` control events.
- Gateway advertises `restore_reconcile_v1` on `/sync/health`, exposes
  device-scoped `GET /sync/watermark`, returns `405` on `POST /sync/device-status`,
  and adds operator routes for writer replacement and recovery bundle
  listing/importing (syntax verified via Node `stripTypeScriptTypes`; Deno CLI
  is not installed on this machine, and pgTAP runs in CI because Docker
  `docker-vmm` is unavailable locally).
- Flutter captures optional `deviceId`/`writerEpoch`/`lastDeviceSequence` on
  `BackupManifest`, suspends sync during restore via
  `SyncRepositoryImpl.runExclusive`, adds a native `file_selector` `.mbos`/`.json`
  picker and read-only reconciliation banner on `BackupRecoveryScreen`, locks
  cloud-linked restored branches via `restore_reconciliation_required` in
  `LocalPostingAuthorizer`, and reconciles online via `WatermarkClient` +
  `PagedDeltaClient` (deduplicating acknowledged bundles by `event_id` +
  `payload_hash`, refusing unlock on hash conflicts or FK violations, advancing
  monotonic `posting_device_sequences` and `document_counters`, and keeping
  retired/revoked writers on quarantine recovery intake).
- Local verification: `flutter analyze --no-pub` passed with **No issues found!**
  (12.9s), and `flutter test --no-pub --reporter compact test/features/backup
  test/features/sync` passed all **127 tests** (00:29), including wrong-branch,
  wrong-passphrase, corrupt-file, offline read-only gate, online
  reconciliation/dedup/advance/unlock, payload-hash conflict, `recovery_import`
  control event, and retired-writer quarantine tests.
- Windows debug integration journeys (`merchant_journey_test` and
  `recovery_journey_test`) were initially blocked while user-started
  `mini_business_os.exe` (PID 11572) held `sqlite3.dll`; after closing it on
  25 December 2026, both passed locally on schema 37 (see C1–C3 verification
  below).

## Role capability matrix and merchant enforcement B1 — 25 December 2026

B1 introduces explicit fail-closed authorization across merchant routes,
repositories, exports, and home navigation (Drift schema 35):

- `AppCapability` (29 capabilities) and `capabilitiesForRole(UserRole)` define
  explicit allow-lists for `owner`, `manager`, `cashier`, `accountant`, and
  `viewer` with zero implicit grants.
- `StaffAccessAuthorizer` enforces active session, single active device,
  non-disabled staff, completed temporary-PIN rotation (`must_change_pin`),
  explicit `user_branch_memberships` (with fallback only to exact non-null
  `users.branch_id` when zero membership rows exist), active branch, and role
  capability.
- Schema 35 adds `user_branch_memberships`, `staff_policy_overrides`,
  `users.must_change_pin`, and `users.pin_updated_at`, backfilling memberships
  only for valid non-null `users.branch_id` rows matching a branch in the same
  merchant, with backup manifest/deserializer compatibility updated in lockstep.
- `ProductRepositoryImpl`, `InventoryRepositoryImpl`, `PartyRepositoryImpl`,
  and `ReportRepositoryImpl` enforce `requireCapability` on reads and writes
  (provisioning seeders `seedDefaultsIfEmpty` and `seedDefaultPartiesIfEmpty`
  remain exempt via internal helpers).
- `app_router.dart`, `ReportsDashboardScreen`, and `MerchantHomeScreen` gate
  every route, Profit & Loss tab (`viewProfitReports`), export action
  (`exportReports`), pulse/attention queries (`viewReports`), and navigation
  cards dynamically against `StaffAuthCubit`.
- `role_capability_matrix_test.dart` verifies all 29 capabilities × 5 roles,
  fail-closed repo/export denial, multi-branch membership grant & revocation,
  temporary PIN rotation blocking capabilities and posting, per-employee policy
  overrides, Solo Owner rule, and locked/viewer report gating.
- Local verification: `flutter analyze --no-pub` passed with **No issues found!**
  (8.5s); full suite reached **739 passed** with B1 tests passing 100% after
  closing the `staff.pin_changed` audit assertion and schema `sync_meta` fixture.

## Owner cloud identity, Decision Inbox v2, and Owner Pulse B2–B3 — 25 December 2026

B2 and B3 implement forward-only Supabase migration
`0011_owner_cloud_decisions_and_pulse.sql`, pgTAP suite
`0007_owner_decisions_and_pulse.test.sql` (16 assertions; CI), gateway role
boundaries, two-step owner pairing/local PIN enrollment, Drift schema 36, and
real expected drawer cash + multi-branch freshness:

- Migration `0011` extends `owner.decision_requests` with transaction, revision,
  payload-hash, policy-version, expiry, reviewer device, emergency override, and
  one-time consumption tracking, adds `owner.owner_branch_memberships`, and
  exposes `service_role`-only RPCs (`create_decision_request`,
  `resolve_decision_v2`, `consume_decision`, `list_decisions`,
  `get_pulse_summary`, `assert_owner_branch_access`).
- Gateway advertises `owner_decisions_v1` and `owner_pulse_v1` and adds
  `/sync/decisions`, `/sync/decisions/:id/consume`, `/owner/decisions`,
  `/owner/decisions/:id/resolve`, and `/owner/pulse` enforcing strict writer vs
  owner vs admin boundaries (verified via Node `stripTypeScriptTypes`: `OK` on
  `index.ts` and `contract_test.ts`; Deno CLI unavailable locally).
- Activation supports a two-step server-first flow (`authorizeCode` →
  `completeLocalEnrollment`) so `OWN-` pairing and production codes never send a
  PIN to the server; local owner PIN is created only after server authorization.
- Drift schema 36 adds the 9 cloud-decision binding columns to
  `approval_requests` (backup manifest/deserializer updated in lockstep).
  `OwnerRemoteRepositoryImpl` replaces legacy `approval_action` with
  `decision_resolution`, enforces binding/expiry/one-time consumption (outside
  rollback so expired state persists), merges server pulse freshness
  (`live`/`stale`/`incomplete`/`offline`/`local`), and computes expected drawer
  cash via `ShiftRepositoryImpl.calculateShiftSummary` (excluding pending bank
  cheques).
- UI updates render consumed/expired/cancelled/emergency-override badges with
  reviewer metadata in `DecisionInboxView`, stale/incomplete branch warnings and
  expected drawer cash in `OwnerPulseView`, and timezone + expected cash + real
  freshness in `OwnerBranchesView` / `DataFreshnessBadge`.
- Physical-device Android/iOS owner pairing and live staging run remain in
  E1–E2; local verification of `flutter analyze --no-pub` passed with
  **No issues found!** (13.0s) and targeted test confirmation runs immediately
  after closing the 5 caught issues (`task-848`: 739/744 before those 5 fixes).

## Merchant settings, tax defaults, POS memory, and real documents D1–D2 — 25 December 2026

D1 and D2 add Drift schema 37 (`merchant_settings` and `products.is_taxable`),
settings UI and authorization, tax defaults on new drafts, POS commercial
memory, pending-cheque safety in checkout, and real PDF/thermal/QR documents:

- Schema 37 creates `merchant_settings` and adds `products.is_taxable`
  (default `true`), with backup manifest, validation, serializer, and
  deserializer updated in lockstep plus `v36 -> v37` migration coverage.
- `SettingsRepositoryImpl` enforces `AppCapability.manageSettings`, writes
  `settings.updated` audit logs, and blocks currency changes after any posted
  transaction. `MerchantSettingsScreen` is mounted at `/settings`.
- `ProductFormScreen` exposes the `product-taxable-switch` toggle defaulted
  from `SettingsRepository.defaultProductTaxable`. `PosCubit` and
  `PurchaseFormCubit` apply `defaultTaxRuleForProduct` to new draft lines
  without altering historical posted invoices or partial-return snapshots.
- `SaleRepository.getLastCustomerUnitPrice` surfaces non-silent price hints in
  `PosScreen` with explicit `"تطبيق"` action (`applyLastCustomerPrice`).
  `BarcodeScannerService` (`UnavailableCameraBarcodeScanner` fallback) exposes
  a camera scan button alongside the always-active keyboard wedge input.
- `SaleRepositoryImpl._checkout` rejects `PaymentMethod.cheque` directly so
  pending cheques cannot inflate collected cash/bank balances.
  `SaleCheckoutDialog` maps bank accounts to `PaymentMethod.bankTransfer` and
  accepts an optional pending cheque (non-walk-in customer + bank account +
  cheque number), leaving the cheque amount in `remainingAmount` and
  registering a `PaymentChequeStatus.pending` row via `PartyRepository.registerCheque`.
- `PurchasePaymentTerms` adds `weekly`, `monthly`, and `openCredit` with
  `defaultDueDateFrom` wired into `PurchaseFormCubit.setPaymentTerms`.
- `BusinessDocumentService` builds real A4 and 80mm thermal PDFs (Arabic and
  English) for sales, purchases, returns, and party statements with a non-PII
  QR reference (`mbos:doc:v1:<branch>:<type>:<no>:<minorUnits>:<currency>`),
  plus deterministic `EscPosReceiptBuilder` bytes and honest
  `OfflineThermalPrinterService` disconnected status. `SaleDetailScreen`
  replaces both placeholder print SnackBars with real PDF/share/ESC-POS
  actions; `PurchaseDetailScreen` and `PartyDetailScreen` add real PDF export
  and share via `ExportDestination`.
- Local verification: `flutter analyze --no-pub` passed with **No issues found!**
  (12.5s, `task-1058`); full suite ran 752/753 passing (`task-1058`), and the
  single new test failure (cash return requiring an open drawer shift in
  `settings_and_tax_test.dart`) passed 4/4 in `task-1072` after opening a
  shift, including `schema_migration_test.dart`, `sync_outbox_table_test.dart`,
  and `pos_commercial_memory_and_documents_test.dart`.
- Open hardware checks (E2): physical Android camera plugin/scan testing and
  physical Windows/Android thermal printer testing. Windows debug integration
  journeys passed locally on 25 December 2026 (see C1–C3 verification below).

## Operational reports, shared filters, navigation shell, and localization D3–D4 — 25 December 2026

D3 and D4 add a shared SQL/export filter model, the Operations & Treasury
report tab, actionable debt shortcuts, responsive mobile/desktop navigation
including `/settings`, and persisted Arabic RTL / English LTR switching:

- `ReportFilter` passes branch, staff, customer, supplier, product, category,
  payment method, and money account filters from `ReportsDashboardScreen`
  through `ReportsCubit` into `ReportRepositoryImpl` SQL queries and
  `CsvExportService` headers (leaving the unfiltered 100k-invoice SQL path
  untouched).
- `OperationsActivityReport` and `OperationsReportView` cover stock movements,
  stock counts, damaged/adjustment counts, money accounts, cheque statuses,
  open/closed shifts + variance, and approval request counts with
  capability-gated navigation shortcuts. `DebtsReportView` exposes quick open,
  collect/pay, and PDF statement share actions gated by B1 capabilities.
- `LocaleCubit` (persisted via `SecureLocaleStorage`) and `AppStrings` wire
  Arabic RTL and English LTR across `MiniBusinessOSApp` and
  `MerchantHomeScreen` (exact Arabic defaults preserved).
- `MerchantHomeScreen` renders a mobile bottom navigation bar (`الرئيسية`,
  `المبيعات`, `الحسابات`, `المزيد`) with `+ عملية` quick-action FAB below
  800px, and a B1-filtered desktop sidebar (`Material` surface, short labels,
  compact icon rail at narrow widths/large text, `/settings` included) at
  800px+, while preserving `SyncCubit` reuse across layout resizes.
- Local verification: `flutter analyze --no-pub` passed with **No issues found!**
  (8.6s, `task-1200`); net **765/765** tests green (`task-1175`: 741 passed
  outside home/sidebar tests, `task-1200`: 24/24 passed after switching the
  sidebar surface to `Material`, short sidebar labels, scrollable overflow
  sheet ordering, and `tester.pump()` in `navigation_and_localization_test`).
- Still open in E2/follow-up: 100k-invoice profile performance rerun with
  filters, field usability testing, and extracting strings for remaining
  secondary screens.

## Admin Control Plane v2 C1–C3 — 25 December 2026

C1–C3 add forward-only Supabase migration `0012_admin_control_plane_v2.sql`,
pgTAP suite `0008_admin_control_plane_v2.test.sql` (16 assertions; CI),
gateway RBAC/AAL2/C1–C3 routes, the upgraded `supabase/admin/index.html`
operator console, and Flutter client/sanitizer/cache integration:

- Migration `0012` creates the `admin` schema (`operators` with 5 RBAC roles,
  scoped time-limited `support_access_grants`, `operator_messages`,
  `error_reports`, `support_tickets`, `feature_flags`, `telemetry_events`),
  enforces append-only `admin_audit_logs` via `trg_admin_audit_append_only`
  with `admin.redact_jsonb`, extends merchant/branch/subscription/device
  metadata and archival, updates `get_device_licence`, and exposes
  `service_role`-only RPCs (`update_merchant_v2`, `update_branch_v2`,
  `transition_subscription`, `record_payment_idempotent`, `manage_device`,
  `create_message`, `list_device_messages`, `report_error`, `create_ticket`,
  `update_ticket`, `get_ticket_attachment`, `upsert_feature_flag`,
  `resolve_feature_flags`, `record_telemetry_event`, `get_fleet_kpis`) with
  deny-all RLS on every new table.
- Gateway (`supabase/functions/gateway/index.ts`) rejects shared dev tokens and
  AAL1 sessions in production, resolves active `admin.operators` rows, enforces
  the 5-role permission matrix (including `audit:view_details`), adds all
  C1–C3 operator routes plus device-authenticated `/sync/messages`,
  `/sync/errors`, `/sync/feature-flags`, and `/sync/telemetry`, and advertises
  `admin_control_v2`, `operator_messages_v1`, `error_reporting_v1`,
  `feature_flags_v1`, and `telemetry_v1`.
- `supabase/admin/index.html` replaces raw bearer-token paste with Supabase
  Auth sign-in, session refresh, logout, TOTP MFA enrollment/verify (AAL2),
  permission-gated controls, and tabs for Fleet KPIs, Merchants/Branches/
  Subscriptions/Payments/Devices/Codes, Messages, Errors/Tickets/Grants,
  Feature Flags, and Append-Only Audit Logs.
- Flutter adds `operator_control_models.dart` (`PiiSanitizer`,
  `TelemetryEventNames`, `OperatorMessage`, `SanitizedErrorReport`,
  `FeatureFlagSet`, `TelemetryEvent`), `OperatorControlCache` (offline
  `sync_meta` persistence with zero schema bump), `ServerCloudSyncClient`
  endpoints, and `test/features/sync/control_plane_client_test.dart`.
- Local verification:
  - Node `stripTypeScriptTypes`: `TS OK` on `index.ts` and `contract_test.ts`.
  - Node inline JS syntax parse: `HTML JS OK` on `supabase/admin/index.html`.
  - `flutter analyze --no-pub`: **No issues found!** (3.0s).
  - Full suite (`task-1264`): **760/760 `All tests passed!`** (01:16).
  - Windows debug integration journeys (25 December 2026, Drift schema 37, after
    closing user `mini_business_os.exe`):
    - `flutter test -d windows --no-pub integration_test/merchant_journey_test.dart`:
      **1/1 `All tests passed!`** (`local demo: activated owner, credit sale, collection and shift close`, build 144.0s, total 2m34s).
    - `flutter test -d windows --no-pub integration_test/recovery_journey_test.dart`:
      **1/1 `All tests passed!`** (`local encrypted backup rejects stale restore after offline post and reopen`, build 19.6s, total 32s).
- CI verification (`Flutter CI` run `51779844432`, 25 December 2026, commit
  `9d3efdb` on `master`,
  https://github.com/sayedsaad96/mini_business_os/actions/runs/51779844432):
  - `Supabase pgTAP and gateway contract` (`1m28s`, **success**): Deno type
    check, Deno gateway contract tests (`contract_test.ts`), local Supabase
    startup (`0001`–`0012`), pgTAP on a clean database (`0001`–`0008`), and the
    previous-to-head upgrade path (`0011 → 0012`) plus pgTAP re-run all passed
    (following the `9d3efdb` fixes preserving `device_role` / epoch `0` in
    `public.get_device_licence`, explicit `branches.writer_epoch` update in
    `sync.replace_branch_writer`, and active-owner check + `retired_reason` in
    `owner.replace_writer`).
  - `Analyze, test, and build Windows` (`11m16s`, **success**): locked
    `flutter pub get --enforce-lockfile`, `flutter analyze`, full Flutter test
    suite, Windows `merchant` and `recovery` qualification journeys, and Windows
    release build all passed.
  - `Build Android debug` (`4m46s`, **success**): debug APK build passed
    (`Run Android qualification journeys` skipped because it runs only via
    manual `workflow_dispatch`).
- Remaining external / E1–E3 items: live Supabase staging deploy & Storage
  attachments, physical Windows/Android/iOS device & printer/camera tests,
  signing keys / signed candidate builds, and 100k-invoice profile performance
  rerun.

## Local verification on 24 November 2026

| Check | Evidence |
| --- | --- |
| Windows merchant journey | Passed on the Flutter Windows debug runner with schema 32. Covers demo activation, cashier creation, a weighted purchase, cash and credit sales, collection, refund, exchange and reconciliation with the shift and daily report. |
| Windows recovery journey | Passed on the Flutter Windows debug runner with schema 32. Reopened the database, rejected a stale encrypted restore, restored a fresh same-scope snapshot and checked event identity, provenance and numbering across a retry. |
| Android distribution checks | The legacy APK failed on its `com.example` ID, debug certificate and absent Internet permission. The release build guard rejected missing identity settings. The release APK and AAB built with a synthetic ID and key, and the verifier confirmed the certificate fingerprints, APK identity and Internet permission. |
| Windows signature gate | SignTool rejected the unsigned development runner. A trusted signing certificate and timestamp provider are required for the distribution run. |
| Staging and physical devices | Staging work was deferred. Android runtime checks on a reference device and signed-package installation checks remain open. |

## Build candidates

The [Signed release candidates workflow](../../.github/workflows/signed-candidates.yml)
runs ordinary CI first. Dispatch it on a reviewed release ref. Configure the
`android-signing` and `windows-signing` environments with deployment restrictions
and reviewers appropriate to the repository. The workflow uploads candidate
artifacts to its run.

| Environment | Variables | Secrets |
| --- | --- | --- |
| `android-signing` | `MBOS_ANDROID_APPLICATION_ID`, `MBOS_ANDROID_CERTIFICATE_SHA256`, `MBOS_LICENCE_PUBLIC_KEY` | `MBOS_ANDROID_KEYSTORE_B64`, `MBOS_ANDROID_STORE_PASSWORD`, `MBOS_ANDROID_KEY_ALIAS`, `MBOS_ANDROID_KEY_PASSWORD` |
| `windows-signing` | `MBOS_WINDOWS_CERTIFICATE_SHA256`, `MBOS_WINDOWS_TIMESTAMP_URL`, `MBOS_LICENCE_PUBLIC_KEY` | `MBOS_WINDOWS_PFX_B64`, `MBOS_WINDOWS_PFX_PASSWORD` |

Set `MBOS_SERVER_URL` in both signing environments to the approved HTTPS
candidate backend (the deployed gateway function URL). The workflow passes
the URL to the Flutter build so the installed candidate can reach activation
and sync during qualification. Also set `MBOS_LICENCE_PUBLIC_KEY` to the
65-byte uncompressed P-256 public point matching the gateway's
`LICENCE_SIGNING_KEY_PKCS8_B64` secret; the signed-candidate builds now fail
without it, so a candidate can never ship unable to verify licences offline.

Use the owner-approved package ID and certificate fingerprints. Use the Android
key that signs the build artifacts. With Play App Signing, also verify the
certificate on the installed build from the Play test track. Keep the private
keys and passphrases in the signing environment or approved key provider.

For an authorized local Android signing run, provide
`MBOS_ANDROID_KEYSTORE` as the absolute keystore path together with the Android
variables and password settings above. Set `MBOS_ANDROID_BUILD_TOOLS` to the
installed Android SDK build-tools directory before running verification.

```powershell
flutter pub get --enforce-lockfile
flutter build appbundle --release "--dart-define=MBOS_SERVER_URL=$env:MBOS_SERVER_URL" "--dart-define=MBOS_LICENCE_PUBLIC_KEY=$env:MBOS_LICENCE_PUBLIC_KEY"
flutter build apk --release "--dart-define=MBOS_SERVER_URL=$env:MBOS_SERVER_URL" "--dart-define=MBOS_LICENCE_PUBLIC_KEY=$env:MBOS_LICENCE_PUBLIC_KEY"
./tool/release/verify-android.ps1 `
  -Apk build/app/outputs/flutter-apk/app-release.apk `
  -Bundle build/app/outputs/bundle/release/app-release.aab
```

The Flutter release command regenerates the Android plugin registration for
release mode. Keep that step enabled so it excludes development plugins such as
`integration_test`.

For Windows portable distribution, the workflow verifies the Authenticode
signature and timestamp on the executable before archiving the complete runner
directory. The ZIP contains the signed executable and its runtime files. For a
key provider using the Windows certificate store, make the approved signing key
available in the current user store and run the local script on that runner.

```powershell
flutter build windows --release "--dart-define=MBOS_SERVER_URL=$env:MBOS_SERVER_URL" "--dart-define=MBOS_LICENCE_PUBLIC_KEY=$env:MBOS_LICENCE_PUBLIC_KEY"
./tool/release/sign-windows.ps1 `
  -Executable build/windows/x64/runner/Release/mini_business_os.exe
```

If a development installation holds records, leave it installed. Export an
encrypted portable backup from its supported export path and verify the backup
scope and history in preview on the candidate. Qualify the supported recovery
path on synthetic data with the old and new package IDs side by side. Compare
open balances, stock, document counters, and queued events before authorizing
the move. Preserve the prior installation until the transfer is accepted.

## Local and device journeys

```sh
flutter analyze --no-pub
flutter test --no-pub
flutter test -d windows --no-pub integration_test/merchant_journey_test.dart
flutter test -d windows --no-pub integration_test/recovery_journey_test.dart
flutter test -d <android-device-id> --no-pub integration_test/merchant_journey_test.dart
flutter test -d <android-device-id> --no-pub integration_test/recovery_journey_test.dart
```

The local integration tests use synthetic data and test authority. Review their
results alongside the repository tests and the
[Profile performance evidence](performance-baseline.md). Windows CI runs both
journeys. Dispatch Flutter CI with `run_android_journeys` to run them on an
Android emulator. For the candidate device
run, install the verified package, record the installed identity and signer,
then walk through activation, employee sign-in, opening and closing the shift,
sale and purchasing flows, the owner view, and recovery. Exercise keyboard and
narrow layout on Windows, touch on Android, and the owner flow on an iOS device
if iOS is in the release. Record an explicit hold for any required platform or
backend run with missing evidence.

## Business integrity evidence

The paths below identify local tests to inspect and run. Staging or device
evidence is still required where indicated. The cases correspond to §14 of the
[business integrity contract](../18_BUSINESS_INTEGRITY_CONTRACT.md).

| Case | Local evidence | Qualification still requires |
| --- | --- | --- |
| 1. Fractional stock and half-piastre valuation | `stock_valuation_test.dart`, `sale_repository_test.dart`, `return_repository_test.dart` | Reconcile stock movements, balance and value for the same sale-and-return run. |
| 2. Mixed tax, discounts and partial returns | `invoice_tax_test.dart`, `sale_repository_test.dart`, `return_repository_test.dart` | Record the source invoice and refund totals on a candidate device. |
| 3. Cash, credit and later collection | `financial_posting_test.dart`, `merchant_journey_test.dart` | Match the device journal, account and customer balances. |
| 4. Supplier return settlements | `financial_posting_test.dart`, `return_repository_test.dart` | Verify the cash and on-account settlements on the candidate. |
| 5. Retry, void and changed payload | `posting_gateway_test.dart`, `return_repository_test.dart` | Verify the combined trace for duplicate return or void attempts. |
| 6. Exchange and paid-invoice review | `return_repository_test.dart`, `posting_authorization_test.dart`, `merchant_journey_test.dart` | Inspect both stock legs, net cash and saved allocation evidence. |
| 7. Drawer, shift and staff handoff | `shift_repository_test.dart`, `posting_authorization_test.dart` | Exercise staff handoff while closing is pending on a candidate device. |
| 8. Interruption, lost acknowledgement and ordering | `posting_gateway_test.dart`, `sync_outbox_integration_test.dart`, `sync_repository_test.dart` | Inject failures against staging and compare verified local and server effects. |
| 9. Scope, viewer and approval | `posting_authorization_test.dart`, `approval_service_test.dart`, `owner_repository_test.dart` | Verify server decisions and audit with separate operator, owner and tenant identities. |
| 10. Branch independence and owner aggregation | `financial_posting_test.dart`, `product_repository_test.dart`, `inventory_repository_test.dart` | Edit in each staging branch and compare the owner’s acknowledged aggregation. |
| 11. Backup scope, staleness and replacement | `restore_reconciliation_test.dart`, `recovery_journey_test.dart` | Reconcile a staged backup against newer history and exercise writer replacement. |
| 12. Staff revocation, entitlement and clock rollback | `staff_repository_test.dart`, `activation_repository_test.dart`, `sync_repository_test.dart` | Exercise each refusal against the deployed device and entitlement policy. |
| 13. Server row, storage and device isolation | Local posting and owner scope tests | Run server policies with two merchants, two branches and distinct owner and device identities. |
| 14. Activation retry, demo and writer generations | `activation_repository_test.dart`, `sync_repository_test.dart`, `restore_reconciliation_test.dart` | Exercise lost activation response, original-device retry and retired-writer quarantine in staging. |

## Staging and rollback exercise

1. Seed two branches and a second merchant in the approved staging deployment.
   Capture opening balances, document counters and the initial sync state.
2. Run the merchant and recovery journeys on the candidate devices. Track posting
   errors, balance differences, queue age, auth/restore failures and operation
   timings. Preserve structured logs and redacted reconciliation evidence.
3. Stop the rollout if reconciliation diverges, a branch or role can cross its
   scope, or recovery evidence is missing. Suspend new writes before exercising
   rollback, then preserve the current data and durable local events.
4. Verify a consistent backup in a disposable staging copy. Where later events
   exist, preserve and reconcile them by original IDs before resuming. Compare
   inventory, party balances, cash, tax, document counters and outbox state, and
   record the recovery decision and owner approval.
