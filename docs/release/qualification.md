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
