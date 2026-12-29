# سجل اختبارات Mini Business OS المحلية

26 ديسمبر 2026 · [تقرير الجاهزية](readiness-2026-12-26-ar.md)

الأسماء الأصلية كما سجّلها Flutter وDeno، مرتبة حسب ملف الاختبار. يشير الرقم إلى السطر الذي أبلغ عنه المشغّل إن توفّر. لا يشمل هذا السجل فحوص التدقيق الإضافية أو رحلات الأجهزة.

## [app/auth_navigation_flow_test.dart](../../test/app/auth_navigation_flow_test.dart) · 4

- نجاح · L174 · `activating via UI signs in owner, opens /staff, and switches between /home and /owner`
- نجاح · L174 · `navigating to /owner while locked shows return-to-home actions and navigates back`
- نجاح · L174 · `navigating to /owner as cashier shows access denied with return-to-home button`
- نجاح · L174 · `home sign-in CTA opens StaffSwitchDialog with keypad ready and unlocks /home and /owner`

## [app/full_localization_no_overlap_test.dart](../../test/app/full_localization_no_overlap_test.dart) · 7

- نجاح · L158 · `Pure-Dart localization helpers & exports Money.formatted and Currency labels react to AppLocaleState`
- نجاح · L171 · `Pure-Dart localization helpers & exports formatLocalizedDateTime avoids English AM/PM in Arabic mode`
- نجاح · L181 · `Pure-Dart localization helpers & exports domain enums return Arabic in ar and pure English in en`
- نجاح · L213 · `Pure-Dart localization helpers & exports CsvExportService emits pure Arabic in ar and pure English in en`
- نجاح · L235 · `Pure-Dart localization helpers & exports BusinessDocumentService produces valid English PDF and ESC/POS bytes without Arabic money symbol`
- نجاح · L174 · `Full app UI zero-overlap checks Home toggles ar -> en -> ar cleanly with zero language mixing including alerts & money`
- نجاح · L174 · `Full app UI zero-overlap checks all major routes render with zero Arabic leaks in English mode`

## [app/navigation_and_localization_test.dart](../../test/app/navigation_and_localization_test.dart) · 3

- نجاح · L174 · `mobile renders bottom nav, + action FAB, more sheet and respects cashier permissions`
- نجاح · L174 · `desktop renders sidebar with settings and switches Arabic RTL to English LTR with persistence`
- نجاح · L174 · `desktop sidebar toggles visibility cleanly at wide and compact widths`

## [app/screens/merchant_home_screen_test.dart](../../test/app/screens/merchant_home_screen_test.dart) · 1

- نجاح · L174 · `home uses branch reports and displays inventory exceptions`

## [core/database/database_recovery_screen_test.dart](../../test/core/database/database_recovery_screen_test.dart) · 1

- نجاح · L174 · `an unknown legacy database opens recovery instead of activation`

## [core/database/database_test.dart](../../test/core/database/database_test.dart) · 4

- نجاح · L19 · `AppDatabase Foundation Integration Tests can create and query merchant`
- نجاح · L40 · `AppDatabase Foundation Integration Tests can create and link branch and device`
- نجاح · L82 · `AppDatabase Foundation Integration Tests can create user with hashed PIN and query role`
- نجاح · L102 · `AppDatabase Foundation Integration Tests can write and query audit logs`

## [core/database/financial_tables_test.dart](../../test/core/database/financial_tables_test.dart) · 3

- نجاح · L59 · `Financial Database Tables Integration Tests can insert and retrieve ExpenseEntry with category and payment details`
- نجاح · L88 · `Financial Database Tables Integration Tests can insert and retrieve MoneyTransferEntry between two accounts`
- نجاح · L110 · `Financial Database Tables Integration Tests can insert, retrieve and update CashShiftEntry with reconciliation variance`

## [core/database/parties_tables_test.dart](../../test/core/database/parties_tables_test.dart) · 4

- نجاح · L37 · `Parties & Money Accounts Database Tables Integration Tests can insert and retrieve Customer with credit limit and balances`
- نجاح · L60 · `Parties & Money Accounts Database Tables Integration Tests can insert and retrieve Supplier with contact person and payables balance`
- نجاح · L82 · `Parties & Money Accounts Database Tables Integration Tests can insert and retrieve MoneyAccounts (Cash, Wallet, Bank)`
- نجاح · L121 · `Parties & Money Accounts Database Tables Integration Tests can insert and query PartyTransactions linking party and money account`

## [core/database/products_inventory_tables_test.dart](../../test/core/database/products_inventory_tables_test.dart) · 4

- نجاح · L18 · `Products and Inventory Drift Tables Integration Tests can create and query categories`
- نجاح · L34 · `Products and Inventory Drift Tables Integration Tests can create units with integer and fractional scales`
- نجاح · L65 · `Products and Inventory Drift Tables Integration Tests can insert product with base unit, packaging unit, and query linked records`
- نجاح · L116 · `Products and Inventory Drift Tables Integration Tests can maintain stock levels and append immutable stock movements`

## [core/database/purchase_cost_pool_test.dart](../../test/core/database/purchase_cost_pool_test.dart) · 2

- نجاح · L7 · `replays fractional issue costs before calculating inventory credit`
- نجاح · L121 · `replays legacy correction rounding before a later receipt`

## [core/database/purchases_tables_test.dart](../../test/core/database/purchases_tables_test.dart) · 3

- نجاح · L81 · `Purchases Database Tables Integration Tests can insert and retrieve PurchaseEntry with financial fields and terms`
- نجاح · L121 · `Purchases Database Tables Integration Tests can insert and retrieve PurchaseItemEntry with MWA snapshots and packaging multiplier`
- نجاح · L163 · `Purchases Database Tables Integration Tests can insert and retrieve PurchasePaymentEntry`

## [core/database/returns_tables_test.dart](../../test/core/database/returns_tables_test.dart) · 3

- نجاح · L60 · `Returns & Cancellations Tables Integration Tests can insert and query a ReturnEntry with ReturnItemEntry rows`
- نجاح · L114 · `Returns & Cancellations Tables Integration Tests sales table supports cancellation status, reason and timestamp`
- نجاح · L146 · `Returns & Cancellations Tables Integration Tests purchases table supports cancellation status, reason and timestamp`

## [core/database/roles_approvals_tables_test.dart](../../test/core/database/roles_approvals_tables_test.dart) · 3

- نجاح · L36 · `Roles, Policy Limits & Approvals Database Tables Tests UsersTable supports branchId and user role persistence`
- نجاح · L55 · `Roles, Policy Limits & Approvals Database Tables Tests PolicyLimitsTable stores and retrieves role numeric thresholds`
- نجاح · L82 · `Roles, Policy Limits & Approvals Database Tables Tests ApprovalRequestsTable records audit logs of overrides`

## [core/database/sales_tables_test.dart](../../test/core/database/sales_tables_test.dart) · 4

- نجاح · L97 · `Sales Database Tables Integration Tests can insert and retrieve SaleEntry with all financial fields`
- نجاح · L131 · `Sales Database Tables Integration Tests can insert and retrieve SaleItemEntry with price and cost snapshots`
- نجاح · L177 · `Sales Database Tables Integration Tests can insert and retrieve PaymentEntry linking sale to MoneyAccount`
- نجاح · L216 · `Sales Database Tables Integration Tests can query full invoice with items and payments`

## [core/database/schema_migration_test.dart](../../test/core/database/schema_migration_test.dart) · 46

- نجاح · L149 · `v18 preserves previously posted price reductions`
- نجاح · L149 · `v19 preserves previously posted price reductions`
- نجاح · L149 · `v20 preserves previously posted price reductions`
- نجاح · L149 · `v21 preserves previously posted price reductions`
- نجاح · L149 · `v22 preserves previously posted price reductions`
- نجاح · L149 · `v23 preserves previously posted price reductions`
- نجاح · L149 · `v24 preserves previously posted price reductions`
- نجاح · L149 · `v25 preserves previously posted price reductions`
- نجاح · L149 · `v26 preserves previously posted price reductions`
- نجاح · L149 · `v27 preserves previously posted price reductions`
- نجاح · L149 · `v28 preserves previously posted price reductions`
- نجاح · L149 · `v29 preserves previously posted price reductions`
- نجاح · L149 · `v30 preserves previously posted price reductions`
- نجاح · L149 · `v31 preserves previously posted price reductions`
- نجاح · L202 · `v32 upgrade adds sync pull cursors without touching branch records`
- نجاح · L224 · `v36 upgrade adds merchant_settings and products.is_taxable default true without losing sales`
- نجاح · L261 · `v35 upgrade adds cloud decision binding columns without losing pending requests`
- نجاح · L300 · `v34 upgrade backfills explicit branch memberships and adds PIN rotation and overrides`
- نجاح · L347 · `v17 keeps existing note revisions when adding sale price credits`
- نجاح · L372 · `v16 keeps recorded line tax without guessing its historical rate`
- نجاح · L414 · `v15 preserves return history without fabricating its line tax`
- نجاح · L451 · `v14 preserves historical invoice lines without guessing tax or discount`
- نجاح · L493 · `v13 adds invoice revision history without replacing the approval schema`
- نجاح · L512 · `v12 upgrade keeps PIN cooldowns and historical approvals`
- نجاح · L537 · `v11 upgrade adds local attempt state without changing cheques or users`
- نجاح · L563 · `v10 upgrade adds an empty cheque table`
- نجاح · L578 · `v9 upgrade preserves unassigned catalog and legacy voucher`
- نجاح · L650 · `v4 scopes only products with unanimous branch evidence and preserves shared legacy units`
- نجاح · L702 · `v4 infers only unanimous valid typed party evidence`
- نجاح · L727 · `v8 assigns a sale-only product and retains its original invoice unit`
- نجاح · L778 · `upgrades v7 and enforces one walk-in per branch`
- نجاح · L825 · `upgrades v6 without changing existing balances`
- نجاح · L865 · `upgrades v4 and flags nonzero legacy stock for review`
- نجاح · L921 · `upgrades v5 with stock count tables and indexes`
- نجاح · L962 · `rejects an incomplete v5 schema without applying changes`
- نجاح · L993 · `rejects an incomplete v4 schema without applying changes`
- نجاح · L1015 · `upgrades v3 atomically without changing queued legacy events`
- نجاح · L1045 · `refuses to stamp an incomplete v3 database as migrated`
- نجاح · L1072 · `repairs v2 stamped with early v1 shape and keeps a WAL snapshot`
- نجاح · L1165 · `upgrades the early v1 schema and preserves merchant rows`
- نجاح · L1186 · `upgrades the complete v1 schema without losing merchant rows`
- نجاح · L1238 · `upgrades the complete v2 schema and preserves queued events`
- نجاح · L1269 · `rolls back schema additions when foreign key validation fails`
- نجاح · L1330 · `rejects existing version 0 without altering data`
- نجاح · L1330 · `rejects existing version 999 without altering data`
- نجاح · L1356 · `rejects unknown schema and preserves the original and snapshot`

## [core/database/sync_outbox_table_test.dart](../../test/core/database/sync_outbox_table_test.dart) · 3

- نجاح · L20 · `SyncOutbox Table Database Integration Tests schemaVersion is 37`
- نجاح · L24 · `SyncOutbox Table Database Integration Tests can insert, query pending, and update sync outbox events`
- نجاح · L89 · `SyncOutbox Table Database Integration Tests can record failed sync attempt with retryCount and lastError`

## [core/money/invoice_tax_test.dart](../../test/core/money/invoice_tax_test.dart) · 2

- نجاح · L5 · `mixed tax applies the entire discount before calculating tax`
- نجاح · L39 · `an unconfigured invoice keeps legacy pricing and rejects invalid explicit rates`

## [core/money/money_test.dart](../../test/core/money/money_test.dart) · 9

- نجاح · L7 · `Money Value Object creates Money from minor units`
- نجاح · L14 · `Money Value Object creates Money from major amount safely`
- نجاح · L28 · `Money Value Object value equality`
- نجاح · L34 · `Money Value Object addition and subtraction with same currency`
- نجاح · L42 · `Money Value Object throws ArgumentError on arithmetic with different currencies`
- نجاح · L50 · `Money Value Object multiplication by integer factor`
- نجاح · L55 · `Money Value Object percentage discount calculation using basis points`
- نجاح · L66 · `Money Value Object comparisons and status checks`
- نجاح · L78 · `Money Value Object formats English and Arabic amounts correctly`

## [core/posting/canonical_json_test.dart](../../test/core/posting/canonical_json_test.dart) · 2

- نجاح · L5 · `canonical JSON sorts nested keys and preserves list order`
- نجاح · L28 · `the posting bundle fingerprint matches the Postgres contract fixture`

## [core/posting/posting_gateway_test.dart](../../test/core/posting/posting_gateway_test.dart) · 10

- نجاح · L100 · `retries return durable receipt and reject changed requests`
- نجاح · L141 · `retry after reopening returns the original receipt`
- نجاح · L161 · `rejects inactive scope before applying`
- نجاح · L171 · `rejects unscoped staff and viewer roles`
- نجاح · L188 · `writes bundle hash from canonical effects and scope`
- نجاح · L223 · `parallel allocations within one posting get distinct numbers`
- نجاح · L237 · `rolls back effects and allocations on failure`
- نجاح · L271 · `rolls back invoice and receipt when audit_logs insert fails`
- نجاح · L271 · `rolls back invoice and receipt when sync_outbox insert fails`
- نجاح · L315 · `concurrent postings allocate distinct numbers`

## [core/quantity/quantity_input_test.dart](../../test/core/quantity/quantity_input_test.dart) · 2

- نجاح · L5 · `parses Arabic and Latin decimals exactly at the unit scale`
- نجاح · L10 · `rejects fractions that the unit cannot represent`

## [core/quantity/quantity_test.dart](../../test/core/quantity/quantity_test.dart) · 13

- نجاح · L7 · `exact rescaling converts one meter to 1000 raw units`
- نجاح · L13 · `exact rescaling applies packaging before testing base-unit precision`
- نجاح · L19 · `exact rescaling rejects a fractional piece and invalid target scale`
- نجاح · L27 · `exact rescaling rejects results outside the signed integer range`
- نجاح · L35 · `Quantity Value Object creates integer quantity (piece/unit)`
- نجاح · L42 · `Quantity Value Object creates fractional quantity safely (e.g. 49.525 meters)`
- نجاح · L49 · `Quantity Value Object value equality with same scale`
- نجاح · L55 · `Quantity Value Object value equality with different scales (equivalent quantities)`
- نجاح · L61 · `Quantity Value Object addition and subtraction with same scale`
- نجاح · L69 · `Quantity Value Object addition across different scales auto-normalizes to higher precision`
- نجاح · L82 · `Quantity Value Object multiplication by integer factor`
- نجاح · L89 · `Quantity Value Object convert to target scale`
- نجاح · L96 · `Quantity Value Object formatting in Arabic and English with unit name`

## [core/quantity/stock_valuation_test.dart](../../test/core/quantity/stock_valuation_test.dart) · 3

- نجاح · L5 · `preserves fractional piastre pack cost`
- نجاح · L16 · `rounds half up and consumes the last residual`
- نجاح · L39 · `rejects invalid balances and issues`

## [features/activation/activation_client_test.dart](../../test/features/activation/activation_client_test.dart) · 17

- نجاح · L55 · `ActivationRegistration parses the server payload and keeps server identities verbatim`
- نجاح · L70 · `ActivationRegistration parses an owner pairing registration without a writer binding`
- نجاح · L79 · `ActivationRegistration rejects writer registrations without an epoch or writer identity`
- نجاح · L111 · `ActivationRegistration rejects payloads missing required identity fields`
- نجاح · L120 · `ActivationRegistration rejects payloads without an entitlement expiry`
- نجاح · L131 · `HttpActivationClient contract sends the redemption request and returns the registration`
- نجاح · L164 · `HttpActivationClient contract derives the code kind from its prefix and honours explicit overrides`
- نجاح · L207 · `HttpActivationClient contract derives a stable device-bound idempotency key across retries`
- نجاح · L237 · `HttpActivationClient contract a consumed or expired code surfaces as a server rejection`
- نجاح · L256 · `HttpActivationClient contract a retry of the same device returns the original registration`
- نجاح · L302 · `ActivationRepositoryImpl production redemption server redemption persists server-issued identities atomically`
- نجاح · L341 · `ActivationRepositoryImpl production redemption a second device with the same code activates its own database rows`
- نجاح · L374 · `ActivationRepositoryImpl production redemption an already activated device refuses redemption without a server call`
- نجاح · L403 · `ActivationRepositoryImpl production redemption a failed redemption leaves no partial rows behind`
- نجاح · L429 · `ActivationRepositoryImpl production redemption a retry after a lost response reuses the same device-bound idempotency key`
- نجاح · L473 · `ActivationRepositoryImpl production redemption owner pairing persists the owner device role without a writer binding`
- نجاح · L510 · `ActivationRepositoryImpl production redemption two-step owner pairing authorizes with server without PIN before local enrollment`

## [features/activation/activation_cubit_test.dart](../../test/features/activation/activation_cubit_test.dart) · 5

- نجاح · L42 · `ActivationCubit initial state is ActivationInitial with default values`
- نجاح · L49 · `ActivationCubit checkStatus emits ActivationInitial when unactivated`
- نجاح · L54 · `ActivationCubit activate emits Loading then Success on valid code`
- نجاح · L76 · `ActivationCubit activate emits Loading then Failure on invalid code`
- نجاح · L96 · `ActivationCubit activation failures do not echo the submitted code or PIN`

## [features/activation/activation_payload_test.dart](../../test/features/activation/activation_payload_test.dart) · 5

- نجاح · L7 · `ActivationPayload & BusinessPreset Domain Models BusinessPreset defines correct properties and localized names`
- نجاح · L21 · `ActivationPayload & BusinessPreset Domain Models parses garment supplies demo activation code`
- نجاح · L30 · `ActivationPayload & BusinessPreset Domain Models parses supermarket demo activation code`
- نجاح · L38 · `ActivationPayload & BusinessPreset Domain Models a known demo accepts a preset override`
- نجاح · L43 · `ActivationPayload & BusinessPreset Domain Models throws on empty or invalid short code`

## [features/activation/activation_repository_test.dart](../../test/features/activation/activation_repository_test.dart) · 12

- نجاح · L24 · `ActivationRepositoryImpl demo storage is separated from existing production files and credentials`
- نجاح · L34 · `ActivationRepositoryImpl production activation refuses unprovisioned redemption but reads real devices`
- نجاح · L62 · `ActivationRepositoryImpl initially reports unactivated device`
- نجاح · L73 · `ActivationRepositoryImpl activates device and persists merchant, branch, device and audit log atomically`
- نجاح · L106 · `ActivationRepositoryImpl enrolls the owner with a branch-bound PIN`
- نجاح · L118 · `ActivationRepositoryImpl rejects the default owner PIN without activating`
- نجاح · L132 · `ActivationRepositoryImpl repeated activation preserves the original device and owner`
- نجاح · L154 · `ActivationRepositoryImpl fails closed when more than one device is active`
- نجاح · L175 · `ActivationRepositoryImpl custom preset overrides default when activating`
- نجاح · L187 · `ActivationRepositoryImpl operating scope is selected from the active device`
- نجاح · L219 · `ActivationRepositoryImpl fails on invalid activation code without modifying DB`
- نجاح · L233 · `ActivationRepositoryImpl an unrecognized code cannot create a local business or owner`

## [features/activation/activation_screen_test.dart](../../test/features/activation/activation_screen_test.dart) · 4

- نجاح · L174 · `ActivationScreen Widget & Flow Tests unactivated device opens ActivationScreen with presets and code input`
- نجاح · L174 · `ActivationScreen Widget & Flow Tests production activation shows unavailable status without demo inputs`
- نجاح · L174 · `ActivationScreen Widget & Flow Tests a nonactivated production build blocks direct business routes`
- نجاح · L174 · `ActivationScreen Widget & Flow Tests can activate device and navigate to Merchant Home`

## [features/activation/device_licence_test.dart](../../test/features/activation/device_licence_test.dart) · 33

- نجاح · L64 · `DeviceLicenceVerifier accepts a correctly signed licence and exposes its payload`
- نجاح · L72 · `DeviceLicenceVerifier rejects a tampered payload`
- نجاح · L81 · `DeviceLicenceVerifier rejects a signature from another key`
- نجاح · L94 · `DeviceLicenceVerifier refuses use after the offline grace deadline`
- نجاح · L107 · `DeviceLicenceVerifier refuses a suspended subscription inside the paid period`
- نجاح · L114 · `DeviceLicenceVerifier refuses a device clock rolled back before issuance`
- نجاح · L124 · `DeviceLicenceVerifier parses an owner pairing licence without a writer binding`
- نجاح · L135 · `DeviceLicenceVerifier rejects writer licences with invalid writer bindings`
- نجاح · L153 · `DeviceLicenceVerifier keyring verifies tokens from any configured key using key_id`
- نجاح · L169 · `DeviceLicenceVerifier keyring rejects unknown, missing or malformed key ids`
- نجاح · L197 · `DeviceLicenceVerifier legacy token without key_id uses the single-key default`
- نجاح · L204 · `DeviceLicenceVerifier a token signed by a removed key is rejected after rotation`
- نجاح · L213 · `DeviceLicenceVerifier parse rejects malformed tokens`
- نجاح · L243 · `activation licence storage a valid licence is stored as production credentials`
- نجاح · L257 · `activation licence storage a licence for another device refuses activation entirely`
- نجاح · L273 · `activation licence storage a missing licence refuses activation when a verifier is set`
- نجاح · L289 · `activation licence storage a signed licence refuses activation when no verifier is configured`
- نجاح · L390 · `posting authorizer licence enforcement a usable licence supplies its writer epoch`
- نجاح · L406 · `posting authorizer licence enforcement an expired grace refuses new postings`
- نجاح · L422 · `posting authorizer licence enforcement a suspended licence refuses new postings`
- نجاح · L432 · `posting authorizer licence enforcement a production device without a licence refuses postings`
- نجاح · L437 · `posting authorizer licence enforcement a tampered licence refuses postings`
- نجاح · L449 · `posting authorizer licence enforcement demo devices without credentials keep epoch 1`
- نجاح · L458 · `posting authorizer licence enforcement an owner pairing device refuses operational postings`
- نجاح · L468 · `posting authorizer licence enforcement a cleared production-pinned device stays restricted`
- نجاح · L509 · `posting authorizer licence enforcement a pinned device without a verification key refuses postings`
- نجاح · L539 · `posting authorizer licence enforcement a licence bound to another branch or device refuses postings`
- نجاح · L559 · `posting authorizer licence enforcement a rolled-back device clock refuses postings`
- نجاح · L577 · `posting authorizer licence enforcement a disabled staff member refuses postings with the approved message while reads stay available`
- نجاح · L610 · `posting authorizer licence enforcement trusted device status, epoch, entitlement and clock references gate new postings`
- نجاح · L767 · `secure licence store demo/production isolation production pinning survives clearing or corrupting credentials`
- نجاح · L794 · `secure licence store demo/production isolation demo storage is isolated from production credentials`
- نجاح · L818 · `secure licence store demo/production isolation demo mode is unaffected by production credentials on disk`

## [features/auth/approval_service_test.dart](../../test/features/auth/approval_service_test.dart) · 5

- نجاح · L81 · `ApprovalService Evaluation Logic Tests Solo Operator Rule: Owner is ALWAYS allowed without prompting approval`
- نجاح · L97 · `ApprovalService Evaluation Logic Tests Cashier discount within limit is Allowed without approval`
- نجاح · L113 · `ApprovalService Evaluation Logic Tests Cashier discount above limit Requires Manager approval`
- نجاح · L133 · `ApprovalService Evaluation Logic Tests Cashier refund exceeding 500 EGP Requires Manager approval`
- نجاح · L152 · `ApprovalService Evaluation Logic Tests Cashier invoice cancellation requires manager approval`

## [features/auth/pin_attempts_test.dart](../../test/features/auth/pin_attempts_test.dart) · 4

- نجاح · L75 · `failed login attempts persist after closing and reopening SQLite`
- نجاح · L111 · `manager and owner reviews share the durable branch attempt limit`
- نجاح · L147 · `unlock and sign-in share cooldown, which grows and resets after success`
- نجاح · L209 · `portable backup omits local attempt state and restore preserves it`

## [features/auth/posting_authorization_test.dart](../../test/features/auth/posting_authorization_test.dart) · 70

- نجاح · L380 · `checkout requires an authenticated staff session inside the repository`
- نجاح · L390 · `changing branch time requires its owner and records the setting`
- نجاح · L412 · `a cashier cannot credit a customer return above the refund limit without approval`
- نجاح · L473 · `a cash refund requires the operator shift and records the ledger attribution`
- نجاح · L524 · `exchange first clears source debt and posts the same net collection only once`
- نجاح · L635 · `cashier requires approval to void an invoice`
- نجاح · L666 · `expense above cashier limit leaves the expense and ledger untouched`
- نجاح · L681 · `expense approval is exact and rolls back with a failed account movement`
- نجاح · L748 · `expense roles enforce an inclusive limit and require owner above the manager cap`
- نجاح · L771 · `revising the expense policy invalidates an unspent approval`
- نجاح · L796 · `shift variance checks allow the owner to reconcile a legacy unassigned drawer`
- نجاح · L814 · `shift variance limit is inclusive and applies to surplus`
- نجاح · L827 · `shift variance requires an authenticated matching approval and freezes the drawer`
- نجاح · L852 · `opening a shift binds it to the current operator and allows a cash expense`
- نجاح · L894 · `cash expense requires the active employee shift even when the drawer has a balance`
- نجاح · L932 · `cashier cannot post a discount above policy without approval`
- نجاح · L943 · `approval binds the exact sale, actor, payload and a single posting`
- نجاح · L980 · `an approval binds the explicit tax rate even when both rates round to zero`
- نجاح · L995 · `lowering a catalog price cannot bypass the discount cap`
- نجاح · L1004 · `switching back to the same cashier invalidates an unused approval`
- نجاح · L1046 · `sale note revisions retain the posted sale, payments and allocations`
- نجاح · L1140 · `sale price correction reduces verified debt and keeps settled payments`
- نجاح · L1254 · `a scheduled sale credit reduces the latest unpaid installments without rewriting payments`
- نجاح · L1350 · `bank refund on a scheduled sale closes the due installments and releases only paid excess`
- نجاح · L1475 · `a fully settled purchase schedule can carry the price difference to the supplier account`
- نجاح · L1543 · `a supplier cheque reversal restores scheduled debt after a price credit and backup`
- نجاح · L1663 · `purchase installment credit verifies the schedule and binds owner approval to its dates`
- نجاح · L174 · `invoice preview shows the installment due date and reduced amount`
- نجاح · L1766 · `a verified sale paid at checkout can be credited once to a named customer`
- نجاح · L1841 · `sale correction applies to debt first and releases only excess voucher allocations`
- نجاح · L1930 · `bank price refund pays only the verified excess and does not credit it to the customer`
- نجاح · L1998 · `cash price refund applies to debt first and follows an approved drawer shift`
- نجاح · L2079 · `price correction keeps the excess on account when a cleared cheque can be reversed`
- نجاح · L174 · `owner chooses a bank account for the price refund from invoice details`
- نجاح · L2149 · `a paid invoice header alone cannot justify customer balance credit`
- نجاح · L174 · `owner explicitly adds a fully paid sale reduction to the customer account`
- نجاح · L2205 · `manager credit requires owner approval for the current outstanding balance`
- نجاح · L2249 · `fully paid purchase reduction becomes verified supplier credit and revalues stock once`
- نجاح · L2312 · `verified purchase excess received into the bank revalues stock and settles supplier credit once`
- نجاح · L2382 · `supplier cash refund settles verified excess, releases the voucher and adds to the open shift`
- نجاح · L2455 · `approved supplier credit leaves only the released voucher amount unapplied`
- نجاح · L2509 · `purchase price credit reduces supplier debt and revalues unissued stock once`
- نجاح · L2611 · `purchase price credit posts the stock and sold-cost shares after 1 sales`
- نجاح · L2611 · `purchase price credit posts the stock and sold-cost shares after 2 sales`
- نجاح · L2803 · `purchase credit after a later receipt preserves replacement stock and historic sales`
- نجاح · L2944 · `purchase price credit follows weighted average through overlapping receipts`
- نجاح · L3082 · `resaleable return retains original cost and reverses weighted purchase credit`
- نجاح · L3298 · `owner reconciles a historical return credit once across backup restore`
- نجاح · L3436 · `historical partial return credit preserves aggregate rounding after a later return with a native adjustment`
- نجاح · L3436 · `historical partial return credit preserves aggregate rounding after a later return with a historical adjustment`
- نجاح · L3609 · `owner reconciles historical return credit after a replacement purchase`
- نجاح · L3702 · `partial resaleable returns each reverse their share of purchase credit`
- نجاح · L3799 · `a backdated sale amid overlapping receipts blocks a price credit`
- نجاح · L3828 · `a backdated replacement sale needs stock history review`
- نجاح · L3853 · `sold stock cannot be assigned to the purchase after an intervening adjustment`
- نجاح · L3879 · `stock issued after preview invalidates owner approval for the purchase credit`
- نجاح · L174 · `owner previews and confirms a purchase credit from invoice details`
- نجاح · L174 · `owner explicitly records the difference on a paid purchase in the supplier account`
- نجاح · L174 · `owner selects the receiving bank for a paid purchase refund`
- نجاح · L4024 · `corrections enforce scope and role and protect revised purchases from voiding`
- نجاح · L4113 · `backup restore preserves revision history and rejects broken links`
- نجاح · L4157 · `only the current owner can restore a backup and it excludes unused approvals`
- نجاح · L4184 · `expired and revised policy approvals leave no postings`
- نجاح · L4214 · `a failed sale rolls back approval consumption, allowing a retry`
- نجاح · L4232 · `manager limit and emergency reason are enforced inside the approval service`
- نجاح · L4263 · `a Viewer and a cashier without the correct branch cannot post a sale`
- نجاح · L4284 · `checkout attaches the verified worker and device, including after rejected identity mismatches`
- نجاح · L4301 · `locking during a gateway write rolls back the document and outbox`
- نجاح · L4341 · `manager PIN review is scoped and preserves the cashier session`
- نجاح · L4365 · `staff PIN changes require an unlocked owner from the same branch`

## [features/auth/role_capability_matrix_test.dart](../../test/features/auth/role_capability_matrix_test.dart) · 6

- نجاح · L166 · `explicit capability matrix allows and denies all 29 capabilities across 5 roles`
- نجاح · L223 · `repositories fail closed when locked, wrong role, or wrong branch`
- نجاح · L354 · `explicit multi-branch memberships grant assigned branches and deny unassigned or null branch`
- نجاح · L421 · `temporary PIN blocks capabilities and posting until rotated without reuse`
- نجاح · L490 · `per-employee policy override supersedes role defaults and Solo Owner rule holds`
- نجاح · L174 · `reports screen hides export and profit tab for viewer and denies locked state`

## [features/auth/roles_approvals_domain_test.dart](../../test/features/auth/roles_approvals_domain_test.dart) · 5

- نجاح · L11 · `Roles & Approvals Domain Unit Tests UserRole provides correct Arabic labels and authority hierarchy`
- نجاح · L29 · `Roles & Approvals Domain Unit Tests PolicyLimit.defaultsFor assigns appropriate thresholds per role`
- نجاح · L59 · `Roles & Approvals Domain Unit Tests ApprovalAction formats value display correctly for percentage and currency`
- نجاح · L77 · `Roles & Approvals Domain Unit Tests ApprovalEvaluationResult states represent Allowed, Required, and Blocked`
- نجاح · L95 · `Roles & Approvals Domain Unit Tests UserProfile reflects active status and branch assignment`

## [features/auth/roles_approvals_screen_test.dart](../../test/features/auth/roles_approvals_screen_test.dart) · 6

- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests StaffManagementScreen renders team list and add button`
- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests owner selects a fresh role and PIN for pending staff`
- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests PolicySettingsScreen renders limit configuration fields`
- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests ApprovalAuditScreen renders log history and filter chips`
- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests ManagerOverrideDialog renders exception details and handles approval`
- نجاح · L174 · `Roles & Approvals Presentation Screens & Dialogs Tests staff, policy, and audit screens self-provide cubits when opened standalone`

## [features/auth/staff_cubit_test.dart](../../test/features/auth/staff_cubit_test.dart) · 3

- نجاح · L199 · `StaffAuthCubit & StaffManagementCubit Tests StaffAuthCubit switches user successfully with valid PIN`
- نجاح · L220 · `StaffAuthCubit & StaffManagementCubit Tests staff login and unlock show the remaining cooldown`
- نجاح · L233 · `StaffAuthCubit & StaffManagementCubit Tests StaffManagementCubit loads and creates team members`

## [features/auth/staff_pin_credentials_test.dart](../../test/features/auth/staff_pin_credentials_test.dart) · 2

- نجاح · L5 · `Argon2id authenticates only the enrolled PIN on its installation and identity`
- نجاح · L65 · `an unverified secure-storage write cannot create a PIN verifier`

## [features/auth/staff_repository_test.dart](../../test/features/auth/staff_repository_test.dart) · 6

- نجاح · L54 · `StaffRepositoryImpl Integration Tests employees with the same PIN get different stored verifiers`
- نجاح · L77 · `StaffRepositoryImpl Integration Tests only correct proof upgrades a legacy PIN and preserves the user`
- نجاح · L120 · `StaffRepositoryImpl Integration Tests PIN login creates a scoped session and lock removes it`
- نجاح · L154 · `StaffRepositoryImpl Integration Tests createStaffMember securely hashes PIN and inserts user`
- نجاح · L178 · `StaffRepositoryImpl Integration Tests verifyAnyManagerOrOwnerPin finds approving manager PIN`
- نجاح · L206 · `StaffRepositoryImpl Integration Tests getStaffMembers filters by branch and active status`

## [features/backup/backup_cubit_test.dart](../../test/features/backup/backup_cubit_test.dart) · 10

- نجاح · L140 · `BackupCubit Unit Tests initial state has idle status and empty history`
- نجاح · L146 · `BackupCubit Unit Tests loadBackupsHistory updates backupsHistory`
- نجاح · L165 · `BackupCubit Unit Tests createBackup creates package and emits success`
- نجاح · L181 · `BackupCubit Unit Tests createBackup emits error status on failure`
- نجاح · L194 · `BackupCubit Unit Tests inspectBackupPayload sets activePackage and validation on success`
- نجاح · L210 · `BackupCubit Unit Tests restoreFromActivePackage creates safety snapshot and restores`
- نجاح · L235 · `BackupCubit Unit Tests restoreFromActivePackage rejects invalid validation without forceOverride`
- نجاح · L264 · `BackupCubit Unit Tests passes branch and passphrase to inspection`
- نجاح · L276 · `BackupCubit Unit Tests invalid inspection clears previously selected package`
- نجاح · L292 · `BackupCubit Unit Tests clearInspected resets activePackage and sets status to idle`

## [features/backup/backup_domain_test.dart](../../test/features/backup/backup_domain_test.dart) · 3

- نجاح · L21 · `Backup Domain Models Unit Tests BackupManifest serializes and deserializes accurately`
- نجاح · L45 · `Backup Domain Models Unit Tests BackupPackage computes valid SHA-256 and detects tampering`
- نجاح · L75 · `Backup Domain Models Unit Tests BackupValidationResult validates matching merchant and integrity correctly`

## [features/backup/backup_repository_test.dart](../../test/features/backup/backup_repository_test.dart) · 20

- نجاح · L111 · `staff backups omit verifiers and keep current local access on restore`
- نجاح · L146 · `staff restored without a PIN cannot use routine activation or reset`
- نجاح · L171 · `branch owner reenrolls the same staff ID with a fresh PIN and explicitly selected role`
- نجاح · L227 · `locking the owner session during restore rolls back the snapshot`
- نجاح · L255 · `a portable staff backup cannot register a replacement device`
- نجاح · L272 · `round trips cheques and rejects invalid ownership atomically`
- نجاح · L298 · `BackupRepositoryImpl Integration Tests branch timezones survive restore and pre-timezone backups use Cairo`
- نجاح · L326 · `BackupRepositoryImpl Integration Tests round trips payment schedules and allocations including releases`
- نجاح · L428 · `BackupRepositoryImpl Integration Tests restores v8 catalog ownership from history and retains it in a current backup`
- نجاح · L461 · `BackupRepositoryImpl Integration Tests rejects an active count without its stock lock atomically`
- نجاح · L489 · `BackupRepositoryImpl Integration Tests round trips active stock counts and large quantities`
- نجاح · L536 · `BackupRepositoryImpl Integration Tests creates backup package with accurate manifest, counts and checksum`
- نجاح · L566 · `BackupRepositoryImpl Integration Tests saves backup package to file and inspects payload correctly`
- نجاح · L634 · `BackupRepositoryImpl Integration Tests restores database state with 100% fidelity across tables`
- نجاح · L671 · `BackupRepositoryImpl Integration Tests backups retain scoped invoice line amounts and restore v14 amounts as unknown`
- نجاح · L760 · `BackupRepositoryImpl Integration Tests round trips movements and clears them for a v6 backup`
- نجاح · L785 · `BackupRepositoryImpl Integration Tests restores v4 stock without inventing historical carrying value`
- نجاح · L812 · `BackupRepositoryImpl Integration Tests restores v7 party ownership from branch evidence`
- نجاح · L848 · `BackupRepositoryImpl Integration Tests preserves accounting-precision values through the backup JSON`
- نجاح · L866 · `BackupRepositoryImpl Integration Tests corrupted checksum throws exception and rolls back without altering DB`

## [features/backup/backup_screen_test.dart](../../test/features/backup/backup_screen_test.dart) · 5

- نجاح · L174 · `BackupRecoveryScreen Widget Tests renders header, security status, action buttons and empty history`
- نجاح · L174 · `BackupRecoveryScreen Widget Tests tapping create backup button initiates backup creation and displays success`
- نجاح · L174 · `BackupRecoveryScreen Widget Tests tapping import button opens import input dialog`
- نجاح · L174 · `BackupInspectDialog & RestoreConfirmDialog Widget Tests BackupInspectDialog displays metadata, integrity badge, and counts`
- نجاح · L174 · `BackupInspectDialog & RestoreConfirmDialog Widget Tests RestoreConfirmDialog displays destructive warning and triggers confirmation`

## [features/backup/restore_reconciliation_test.dart](../../test/features/backup/restore_reconciliation_test.dart) · 8

- نجاح · L200 · `exports posting state and protects it against a stale restore`
- نجاح · L282 · `a missing table or a second tenant prevents any live replacement`
- نجاح · L306 · `saving the same snapshot twice preserves two distinct encrypted files`
- نجاح · L482 · `A4 cloud restore reconciliation rejects wrong branch, wrong passphrase, and corrupt encrypted payload`
- نجاح · L528 · `A4 cloud restore reconciliation manifest captures active device, writer epoch, and last sequence`
- نجاح · L554 · `A4 cloud restore reconciliation cloud-linked restore enforces read-only gate until online reconciliation deduplicates, advances counters, and unlocks posting`
- نجاح · L720 · `A4 cloud restore reconciliation payload hash conflict during reconciliation keeps read-only gate locked`
- نجاح · L794 · `A4 cloud restore reconciliation retired writer stays locked after restore and routes outbox to quarantine recovery`

## [features/expenses/expense_cubits_test.dart](../../test/features/expenses/expense_cubits_test.dart) · 4

- نجاح · L91 · `ExpenseFormCubit & ExpensesListCubit Tests ExpenseFormCubit loads accounts and successfully submits an expense`
- نجاح · L114 · `ExpenseFormCubit & ExpensesListCubit Tests receipt customer list excludes the branch walk-in`
- نجاح · L125 · `ExpenseFormCubit & ExpensesListCubit Tests ReceiptVoucherCubit loads customers, selects customer and records collection`
- نجاح · L145 · `ExpenseFormCubit & ExpensesListCubit Tests DisbursementVoucherCubit loads suppliers, selects supplier and records payment`

## [features/expenses/expense_repository_test.dart](../../test/features/expenses/expense_repository_test.dart) · 4

- نجاح · L55 · `ExpenseRepositoryImpl Integration Tests recordExpense atomically saves expense, deducts from money account, and creates audit log`
- نجاح · L98 · `ExpenseRepositoryImpl Integration Tests rejects an account from another branch and rolls back the expense`
- نجاح · L114 · `ExpenseRepositoryImpl Integration Tests getTotalExpenses correctly computes total sum of expenses`
- نجاح · L149 · `ExpenseRepositoryImpl Integration Tests deleteExpense refunds the deducted amount back to money account`

## [features/expenses/expenses_domain_test.dart](../../test/features/expenses/expenses_domain_test.dart) · 2

- نجاح · L8 · `Expense Domain Models Tests ExpenseCategory standard categories exist and findById returns correct category`
- نجاح · L19 · `Expense Domain Models Tests Expense model holds zero-float Money amount and supports copyWith`

## [features/expenses/expenses_screen_test.dart](../../test/features/expenses/expenses_screen_test.dart) · 4

- نجاح · L174 · `Receipt, Disbursement & Expense Screens Widget Tests ReceiptVoucherScreen renders form elements in Arabic RTL`
- نجاح · L174 · `Receipt, Disbursement & Expense Screens Widget Tests DisbursementVoucherScreen renders form elements in Arabic RTL`
- نجاح · L174 · `Receipt, Disbursement & Expense Screens Widget Tests ExpenseFormScreen renders category chips and amount field`
- نجاح · L174 · `Receipt, Disbursement & Expense Screens Widget Tests cashier confirms an above-limit expense using the manager PIN`

## [features/inventory/inventory_cubit_test.dart](../../test/features/inventory/inventory_cubit_test.dart) · 3

- نجاح · L56 · `InventoryCubit Unit Tests initial state is InventoryInitial`
- نجاح · L60 · `InventoryCubit Unit Tests loadInventory loads stock levels and movements`
- نجاح · L84 · `InventoryCubit Unit Tests adjustStock adjusts quantity and refreshes state`

## [features/inventory/inventory_domain_test.dart](../../test/features/inventory/inventory_domain_test.dart) · 4

- نجاح · L9 · `StockMovement Domain Model & Types StockMovementType defines correct Arabic names and direction properties`
- نجاح · L29 · `StockMovement Domain Model & Types StockMovement creates valid transaction entry with Quantity and Money`
- نجاح · L51 · `StockLevel Domain Model StockLevel computes total inventory valuation deterministically without floats`
- نجاح · L69 · `StockLevel Domain Model StockLevel computes valuation for fractional quantities (e.g. fabric in meters)`

## [features/inventory/inventory_repository_test.dart](../../test/features/inventory/inventory_repository_test.dart) · 7

- نجاح · L54 · `InventoryRepositoryImpl Integration Tests normalizes legacy levels and count to canonical unit scale`
- نجاح · L72 · `InventoryRepositoryImpl Integration Tests displays a legacy fractional piece without rounding it`
- نجاح · L89 · `InventoryRepositoryImpl Integration Tests damage cannot reduce stock below zero`
- نجاح · L96 · `InventoryRepositoryImpl Integration Tests records opening stock and computes initial stock levels correctly`
- نجاح · L123 · `InventoryRepositoryImpl Integration Tests updates stock level with Moving Weighted Average cost upon purchase`
- نجاح · L160 · `InventoryRepositoryImpl Integration Tests adjustStock calculates delta, records movement, updates stock, and writes audit log`
- نجاح · L197 · `InventoryRepositoryImpl Integration Tests recordDamage decrements stock and writes audit log`

## [features/inventory/inventory_screen_test.dart](../../test/features/inventory/inventory_screen_test.dart) · 1

- نجاح · L174 · `Inventory Screen Widget Tests renders inventory overview cards, balances tab and movement ledger`

## [features/inventory/stock_count_repository_test.dart](../../test/features/inventory/stock_count_repository_test.dart) · 8

- نجاح · L282 · `blocks stock writes only for selected branch positions until cancelled`
- نجاح · L323 · `a signed-in reviewer posts one valued adjustment and releases the freeze`
- نجاح · L375 · `operational count queues one bundle for the count and its adjustments`
- نجاح · L395 · `an unchanged count can post after its base unit is migrated`
- نجاح · L425 · `stale snapshot stops posting without releasing its freezes`
- نجاح · L458 · `viewer cannot open a stock count`
- نجاح · L467 · `a restored count preserves the freeze and still validates its snapshot`
- نجاح · L494 · `an adjustment failure rolls back earlier adjustments and lock release`

## [features/inventory/stock_count_screen_test.dart](../../test/features/inventory/stock_count_screen_test.dart) · 2

- نجاح · L174 · `blind count hides balance until submission, then reviews and posts difference`
- نجاح · L174 · `shows an explicit message when the difference exceeds the supported range`

## [features/owner/decision_inbox_view_test.dart](../../test/features/owner/decision_inbox_view_test.dart) · 9

- نجاح · L174 · `OwnerPinConfirmDialog Widget Tests entering 4 digits returns PIN`
- نجاح · L174 · `OwnerPinConfirmDialog Widget Tests canceling dialog returns null`
- نجاح · L174 · `DecisionInboxView Widget Tests renders pending decisions with sensitive badges and categories`
- نجاح · L174 · `DecisionInboxView Widget Tests routine item approval triggers fast 1-tap approve without PIN dialog`
- نجاح · L174 · `DecisionInboxView Widget Tests sensitive item approval opens PIN dialog and verifies PIN before approving`
- نجاح · L174 · `DecisionInboxView Widget Tests rejection opens reason dialog and rejects decision with reason`
- نجاح · L174 · `DecisionInboxView Widget Tests switching to resolved tab displays history items`
- نجاح · L174 · `DecisionInboxView Widget Tests renders empty state when no pending decisions exist`
- نجاح · L174 · `DecisionInboxView Widget Tests renders consumed, expired, cancelled, and emergency override badges in history`

## [features/owner/owner_cloud_contract_test.dart](../../test/features/owner/owner_cloud_contract_test.dart) · 7

- نجاح · L161 · `server decision application an acknowledged decision resolves a pending row exactly once`
- نجاح · L184 · `server decision application a decision update for another tenant or a resolved row is ignored`
- نجاح · L215 · `server decision application an unsupported decision payload fails the session loudly`
- نجاح · L229 · `server decision application a local owner decision is never auto-posted by the decision flow`
- نجاح · L249 · `server decision application create and consume enforce binding, expiry, one-time use, and reviewer metadata`
- نجاح · L403 · `writer retirement and device replacement a revoked writer keeps committed events and loses write access`
- نجاح · L443 · `writer retirement and device replacement the owner shell labels unacknowledged data as local-only`

## [features/owner/owner_cubits_test.dart](../../test/features/owner/owner_cubits_test.dart) · 9

- نجاح · L153 · `OwnerPulseCubit Tests a late result from the previous branch cannot replace the current view`
- نجاح · L166 · `OwnerPulseCubit Tests initial state has default values`
- نجاح · L172 · `OwnerPulseCubit Tests loadMetrics fetches metrics and transitions to loaded`
- نجاح · L192 · `OwnerPulseCubit Tests selectBranch updates selected branch and reloads`
- نجاح · L201 · `DecisionInboxCubit Tests loadDecisions fetches pending and resolved decisions`
- نجاح · L224 · `DecisionInboxCubit Tests approveDecision succeeds for routine request without PIN`
- نجاح · L249 · `DecisionInboxCubit Tests approveDecision succeeds for sensitive request with valid PIN`
- نجاح · L276 · `DecisionInboxCubit Tests approveDecision fails for sensitive request with invalid PIN`
- نجاح · L303 · `DecisionInboxCubit Tests rejectDecision updates status and removes from pending`

## [features/owner/owner_domain_test.dart](../../test/features/owner/owner_domain_test.dart) · 4

- نجاح · L9 · `Owner Domain Models Tests DataFreshness formats labels correctly for live, relative time, and offline`
- نجاح · L29 · `Owner Domain Models Tests BranchPulseSummary holds per-branch operational snapshot`
- نجاح · L52 · `Owner Domain Models Tests OwnerPulseMetrics aggregates overall merchant pulse`
- نجاح · L93 · `Owner Domain Models Tests DecisionItem detects sensitivity rules correctly`

## [features/owner/owner_pulse_view_test.dart](../../test/features/owner/owner_pulse_view_test.dart) · 11

- نجاح · L174 · `DataFreshnessBadge Widget Tests renders "محدث الآن" when freshness is live`
- نجاح · L174 · `DataFreshnessBadge Widget Tests renders offline text when offline`
- نجاح · L174 · `DataFreshnessBadge Widget Tests triggers onRefresh callback when refresh icon is tapped`
- نجاح · L174 · `DataFreshnessBadge Widget Tests shows loading spinner when isRefreshing is true`
- نجاح · L174 · `OwnerPulseView Widget Tests renders loading state when initial or loading without data`
- نجاح · L174 · `OwnerPulseView Widget Tests renders hero sales card and merchant metrics cards in Arabic`
- نجاح · L174 · `OwnerPulseView Widget Tests shows warning banner when any branch is stale or incomplete`
- نجاح · L174 · `OwnerPulseView Widget Tests renders "محتاج انتباهك" alert banner when pending approvals exist`
- نجاح · L174 · `OwnerPulseView Widget Tests allows switching branch via branch filter chips`
- نجاح · L174 · `local data shows unknown branch connectivity`
- نجاح · L174 · `OwnerBranchesView Widget Tests renders branch list with status, sales, and shift info`

## [features/owner/owner_repository_test.dart](../../test/features/owner/owner_repository_test.dart) · 12

- نجاح · L199 · `OwnerRemoteRepositoryImpl Tests competing decisions preserve the first outcome and enqueue once`
- نجاح · L222 · `OwnerRemoteRepositoryImpl Tests an owner cannot decide for another branch or merchant`
- نجاح · L250 · `OwnerRemoteRepositoryImpl Tests a locked or deactivated owner cannot record a decision`
- نجاح · L283 · `OwnerRemoteRepositoryImpl Tests a sensitive persisted request cannot be approved without a PIN`
- نجاح · L296 · `OwnerRemoteRepositoryImpl Tests pulse only reports confirmed collections and reacts to expense and shift changes`
- نجاح · L355 · `OwnerRemoteRepositoryImpl Tests getPulseMetrics returns aggregated multi-branch metrics and branch summaries`
- نجاح · L376 · `OwnerRemoteRepositoryImpl Tests getPulseMetrics filters by branchId when specified`
- نجاح · L383 · `OwnerRemoteRepositoryImpl Tests getPendingDecisions loads pending items and maps sensitivity`
- نجاح · L433 · `OwnerRemoteRepositoryImpl Tests approveDecision atomically updates request, creates audit, and enqueues sync event`
- نجاح · L477 · `OwnerRemoteRepositoryImpl Tests rejectDecision atomically updates request to rejected and enqueues sync event`
- نجاح · L512 · `OwnerRemoteRepositoryImpl Tests a sensitive request records the authenticated owner after PIN confirmation`
- نجاح · L525 · `OwnerRemoteRepositoryImpl Tests pulse computes real expected drawer cash excluding pending cheques and merges server freshness`

## [features/owner/owner_shell_test.dart](../../test/features/owner/owner_shell_test.dart) · 4

- نجاح · L174 · `AppModeSwitcher Widget Tests renders "وضع المالك" in POS mode and triggers toggle on tap`
- نجاح · L174 · `AppModeSwitcher Widget Tests renders "نقطة البيع (الكاشير)" in Owner mode`
- نجاح · L174 · `OwnerShellScreen Widget Tests renders mobile shell with BottomNavigationBar and switches tabs`
- نجاح · L174 · `OwnerShellScreen Widget Tests renders desktop shell with NavigationRail on wide screen`

## [features/parties/cheque_voucher_cubit_test.dart](../../test/features/parties/cheque_voucher_cubit_test.dart) · 2

- نجاح · L24 · `receipt cheque requires a bank account and cheque number`
- نجاح · L38 · `disbursement cheque requires a bank account and cheque number`

## [features/parties/financial_posting_test.dart](../../test/features/parties/financial_posting_test.dart) · 17

- نجاح · L129 · `one 250 receipt settles two invoices and retains the 30 advance`
- نجاح · L182 · `a receipt entered as a cheque has no financial effect before clearing`
- نجاح · L212 · `a cheque clears and reverses once and releases only live allocations`
- نجاح · L393 · `a pending cheque is scoped and can be cancelled without financial effects`
- نجاح · L447 · `supplier cheque reverses the outgoing bank amount and restores its payable`
- نجاح · L515 · `oldest invoice is settled before the newer outstanding invoice`
- نجاح · L531 · `reversing a cheque cleared before scheduling restores the invoice balance`
- نجاح · L608 · `a cheque reversed before scheduling cannot justify an incomplete schedule`
- نجاح · L657 · `manual partial installment keeps its original due date and assigns just 30`
- نجاح · L706 · `calendar installments keep the selected date in the branch timezone`
- نجاح · L735 · `debt aging uses the unpaid installment due date`
- نجاح · L814 · `foreign branch, party, and currency selections roll back the complete voucher`
- نجاح · L897 · `older unlinked vouchers do not cause inferred assignments to invoices`
- نجاح · L942 · `a later voucher allocation prevents invoice cancellation`
- نجاح · L1051 · `a balance return releases only excess allocation from its voucher`
- نجاح · L1075 · `debt aging excludes invoice credits with no installment assignment`
- نجاح · L1109 · `supplier voucher respects the purchase due date rather than creation order`

## [features/parties/parties_cubit_test.dart](../../test/features/parties/parties_cubit_test.dart) · 6

- نجاح · L49 · `PartiesCubit Unit Tests initial state is PartiesInitial`
- نجاح · L53 · `PartiesCubit Unit Tests loadParties seeds defaults and emits PartiesLoaded with customers, accounts and metrics`
- نجاح · L68 · `PartiesCubit Unit Tests switchTab changes active tab index in state`
- نجاح · L76 · `PartiesCubit Unit Tests saveCustomer saves customer and updates state`
- نجاح · L98 · `PartiesCubit Unit Tests saveSupplier saves supplier and updates state`
- نجاح · L119 · `PartiesCubit Unit Tests recordTransaction updates balance and refreshes ledger`

## [features/parties/parties_domain_test.dart](../../test/features/parties/parties_domain_test.dart) · 6

- نجاح · L10 · `Customer Domain Model Unit Tests creates customer with zero balance by default and computes debt state accurately`
- نجاح · L24 · `Customer Domain Model Unit Tests detects debtor, creditor, and credit limit breach states`
- نجاح · L54 · `Supplier Domain Model Unit Tests computes payables, advance credit, and settled states`
- نجاح · L80 · `MoneyAccount Domain Model Unit Tests parses types and provides localized Arabic names`
- نجاح · L93 · `MoneyAccount Domain Model Unit Tests creates MoneyAccount with zero float Money balances`
- نجاح · L110 · `PartyTransaction Domain Model Unit Tests defines correct Arabic transaction types and directions`

## [features/parties/parties_screen_test.dart](../../test/features/parties/parties_screen_test.dart) · 5

- نجاح · L174 · `Parties & Accounts Screen Widget Tests renders parties screen with tabs, metrics and general cash customer`
- نجاح · L174 · `Parties & Accounts Screen Widget Tests shows a legacy unassigned account without offering it for transfers`
- نجاح · L174 · `Parties & Accounts Screen Widget Tests can create a new customer and see it in customers list`
- نجاح · L174 · `Parties & Accounts Screen Widget Tests can open party details commercial memory and see statement of account`
- نجاح · L174 · `Parties & Accounts Screen Widget Tests can record collection from customer inside party detail screen`

## [features/parties/party_repository_test.dart](../../test/features/parties/party_repository_test.dart) · 14

- نجاح · L47 · `PartyRepositoryImpl Integration Tests a customer profile cannot be overwritten from another branch`
- نجاح · L64 · `PartyRepositoryImpl Integration Tests same-phone customers keep separate balances and vouchers by branch`
- نجاح · L100 · `PartyRepositoryImpl Integration Tests unassigned historical parties remain readable and cannot be edited`
- نجاح · L115 · `PartyRepositoryImpl Integration Tests rejects a transfer to another branch and preserves both balances`
- نجاح · L144 · `PartyRepositoryImpl Integration Tests checks that the transfer currency matches the branch accounts`
- نجاح · L157 · `PartyRepositoryImpl Integration Tests posts two opposite legs and safely retries the same transfer`
- نجاح · L186 · `PartyRepositoryImpl Integration Tests attributes cash movements only to a matching open shift`
- نجاح · L223 · `PartyRepositoryImpl Integration Tests account metadata edits keep the posted balance and opening intact`
- نجاح · L243 · `PartyRepositoryImpl Integration Tests seedDefaultPartiesIfEmpty creates general cash customer and primary cash drawer`
- نجاح · L257 · `PartyRepositoryImpl Integration Tests saveCustomer with initial debtor balance creates party and opening transaction`
- نجاح · L287 · `PartyRepositoryImpl Integration Tests saveSupplier with initial payable creates supplier and opening transaction`
- نجاح · L316 · `PartyRepositoryImpl Integration Tests recordPartyTransaction customer collection reduces debt and increases cash drawer`
- نجاح · L363 · `PartyRepositoryImpl Integration Tests recordPartyTransaction supplier settlement reduces payable and decreases cash drawer`
- نجاح · L417 · `PartyRepositoryImpl Integration Tests computes total receivables and total payables accurately without floats`

## [features/parties/payment_allocation_dialog_test.dart](../../test/features/parties/payment_allocation_dialog_test.dart) · 1

- نجاح · L174 · `payment defaults to automatic allocation`

## [features/products/product_domain_test.dart](../../test/features/products/product_domain_test.dart) · 6

- نجاح · L12 · `Unit & Category Domain Models Unit entity distinguishes discrete vs fractional scale`
- نجاح · L34 · `Unit & Category Domain Models Category entity supports Arabic name and equality`
- نجاح · L42 · `Product & Packaging Units Domain Models ProductPackagingUnit converts package quantity to base quantity accurately`
- نجاح · L59 · `Product & Packaging Units Domain Models Product creates valid aggregate with base unit, Money prices and packaging units`
- نجاح · L91 · `PresetCatalogSeeder Service seeds Garment Supplies beachhead units and categories with zero float precision`
- نجاح · L110 · `PresetCatalogSeeder Service seeds Supermarket units and categories`

## [features/products/product_repository_test.dart](../../test/features/products/product_repository_test.dart) · 6

- نجاح · L50 · `ProductRepositoryImpl Integration Tests an existing product cannot be reassigned to another branch`
- نجاح · L91 · `ProductRepositoryImpl Integration Tests each branch resolves its own base and packaging barcodes`
- نجاح · L182 · `ProductRepositoryImpl Integration Tests opening stock uses canonical scale and cannot be applied twice`
- نجاح · L222 · `ProductRepositoryImpl Integration Tests base unit cannot change after a posted movement`
- نجاح · L253 · `ProductRepositoryImpl Integration Tests seedDefaultsIfEmpty seeds units and categories for garment supplies`
- نجاح · L292 · `ProductRepositoryImpl Integration Tests saveProduct creates product with packaging units and opening stock atomically`

## [features/products/products_cubit_test.dart](../../test/features/products/products_cubit_test.dart) · 4

- نجاح · L39 · `ProductsCubit Unit Tests initial state is ProductsInitial`
- نجاح · L43 · `ProductsCubit Unit Tests loadProducts emits Loading then Loaded with categories and units`
- نجاح · L60 · `ProductsCubit Unit Tests saveProduct saves product and updates state`
- نجاح · L86 · `ProductsCubit Unit Tests surfaces a rejected opening stock save to the form`

## [features/products/products_screen_test.dart](../../test/features/products/products_screen_test.dart) · 2

- نجاح · L174 · `Products Screen Widget Tests shows empty state initially and can open ProductFormScreen`
- نجاح · L174 · `Products Screen Widget Tests can create a new product and see it in products list`

## [features/purchases/purchase_form_cubit_test.dart](../../test/features/purchases/purchase_form_cubit_test.dart) · 6

- نجاح · L118 · `PurchaseFormCubit Tests init loads products, suppliers, and money accounts`
- نجاح · L129 · `PurchaseFormCubit Tests addItem, update quantity, update cost, and remove item`
- نجاح · L153 · `PurchaseFormCubit Tests payment modes calculate effectivePaidAmount and remainingAmount correctly`
- نجاح · L178 · `PurchaseFormCubit Tests submitPurchase saves cash purchase and updates inventory & drawer`
- نجاح · L210 · `PurchaseFormCubit Tests submitPurchase saves credit purchase and updates supplier debt`
- نجاح · L234 · `PurchaseFormCubit Tests submitPurchase validates empty cart and missing supplier`

## [features/purchases/purchase_repository_test.dart](../../test/features/purchases/purchase_repository_test.dart) · 12

- نجاح · L135 · `PurchaseRepositoryImpl Integration Tests operational receipt posts one numbered bundle and retries safely`
- نجاح · L168 · `PurchaseRepositoryImpl Integration Tests mixed purchase capitalizes net line cost after discount and tax extraction`
- نجاح · L196 · `PurchaseRepositoryImpl Integration Tests stores discount shares and unknown allocation for manual header tax`
- نجاح · L225 · `PurchaseRepositoryImpl Integration Tests rejects a fully paid purchase for a supplier from another branch`
- نجاح · L253 · `PurchaseRepositoryImpl Integration Tests rejects a payment account from another branch and rolls back the purchase`
- نجاح · L279 · `PurchaseRepositoryImpl Integration Tests a 50 piastre pack keeps its value through the last sale`
- نجاح · L348 · `PurchaseRepositoryImpl Integration Tests a fractional receipt derives the cost per physical meter`
- نجاح · L379 · `PurchaseRepositoryImpl Integration Tests receivePurchase with full cash payment updates stock, MWA, drawer, and audit`
- نجاح · L475 · `PurchaseRepositoryImpl Integration Tests receivePurchase with credit tracks supplier debt and party transaction`
- نجاح · L547 · `PurchaseRepositoryImpl Integration Tests receivePurchase handles bulk packaging multiplier`
- نجاح · L598 · `PurchaseRepositoryImpl Integration Tests retrieves purchases, details, items, and payments`
- نجاح · L662 · `PurchaseRepositoryImpl Integration Tests generateNextInvoiceNumber generates sequential invoice numbers`

## [features/purchases/purchases_cubit_test.dart](../../test/features/purchases/purchases_cubit_test.dart) · 2

- نجاح · L104 · `PurchasesCubit Tests loadPurchases loads purchases with supplier details`
- نجاح · L156 · `PurchasesCubit Tests loadPurchaseDetails loads single purchase with items and payments`

## [features/purchases/purchases_domain_test.dart](../../test/features/purchases/purchases_domain_test.dart) · 9

- نجاح · L14 · `PurchaseInvoice Entity computes isFullyPaid and isCreditPurchase correctly`
- نجاح · L49 · `PurchaseItem & MWA Cost Calculation calculates totalBaseQuantity with packaging unit multiplier`
- نجاح · L69 · `PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly when existing stock is 0`
- نجاح · L94 · `PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly with existing positive stock`
- نجاح · L121 · `PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly with packaging multiplier and fractional weights`
- نجاح · L174 · `PurchaseCart & Line Items adds items and recalculates subtotal and total`
- نجاح · L202 · `PurchaseCart & Line Items handles discounts and tax correctly`
- نجاح · L222 · `PurchaseCart & Line Items updates quantity and removes item when set to zero`
- نجاح · L240 · `PurchasePayment Entity creates payment with standard payment methods`

## [features/purchases/purchases_screen_test.dart](../../test/features/purchases/purchases_screen_test.dart) · 3

- نجاح · L174 · `Purchases Screen & Flow Widget Tests tap "اشتريت" on Home navigates to /purchases/new and displays form`
- نجاح · L174 · `Purchases Screen & Flow Widget Tests fills purchase form and submits cash purchase successfully`
- نجاح · L174 · `Purchases Screen & Flow Widget Tests tap invoice on purchases list opens PurchaseDetailScreen`

## [features/reports/report_file_export_test.dart](../../test/features/reports/report_file_export_test.dart) · 3

- نجاح · L11 · `CSV export preserves the UTF-8 BOM and quoted values`
- نجاح · L20 · `PDF export produces a document from Arabic and quoted CSV`
- نجاح · L28 · `destination receives the exact file name, type and bytes`

## [features/reports/report_large_period_test.dart](../../test/features/reports/report_large_period_test.dart) · 1

- نجاح · L8 · `a 100,000 invoice period preserves exact totals and branch scope`

## [features/reports/report_repository_test.dart](../../test/features/reports/report_repository_test.dart) · 11

- نجاح · L221 · `ReportRepositoryImpl Integration Tests the same posting instant belongs to different branch business dates`
- نجاح · L274 · `ReportRepositoryImpl Integration Tests reports reconcile taxed sales and returns before next midnight`
- نجاح · L375 · `ReportRepositoryImpl Integration Tests getDailyClosingSummary correctly aggregates sales, cogs, profit, expenses and shift`
- نجاح · L404 · `ReportRepositoryImpl Integration Tests daily net collections count posted customer money once and exclude transfers`
- نجاح · L445 · `ReportRepositoryImpl Integration Tests getSalesReport aggregates top products, category breakdown, and staff cashier performance`
- نجاح · L471 · `ReportRepositoryImpl Integration Tests getInventoryValuationReport computes stock capital cost and potential retail value`
- نجاح · L486 · `ReportRepositoryImpl Integration Tests branch reports exclude another catalog while retaining historical inventory value`
- نجاح · L505 · `ReportRepositoryImpl Integration Tests getDebtsAgingReport extracts customer debts and supplier payables`
- نجاح · L523 · `ReportRepositoryImpl Integration Tests debts and advances stay separate within a branch even for inactive parties`
- نجاح · L564 · `ReportRepositoryImpl Integration Tests getProfitLossReport computes P&L accurately`
- نجاح · L582 · `ReportRepositoryImpl Integration Tests CsvExportService generates valid RFC-4180 CSV with UTF-8 BOM`

## [features/reports/reports_cubit_test.dart](../../test/features/reports/reports_cubit_test.dart) · 6

- نجاح · L105 · `ReportsCubit Unit Tests initial state has default tab dailyClosing and today date filter`
- نجاح · L111 · `ReportsCubit Unit Tests selectTab transitions active tab and clears export`
- نجاح · L119 · `ReportsCubit Unit Tests loadReportData fetches daily closing summary when active tab is dailyClosing`
- نجاح · L154 · `ReportsCubit Unit Tests changeDateFilter updates date range and reloads report data`
- نجاح · L165 · `ReportsCubit Unit Tests exportCurrentReportToCsv generates CSV and sets exportedCsv`
- نجاح · L179 · `ReportsCubit Unit Tests profit tab exports the loaded profit and loss figures`

## [features/reports/reports_domain_test.dart](../../test/features/reports/reports_domain_test.dart) · 6

- نجاح · L11 · `Reports Domain Models Unit Tests ReportDateRange calculates accurate bounds across presets`
- نجاح · L31 · `Reports Domain Models Unit Tests custom dates include the whole final calendar day`
- نجاح · L41 · `Reports Domain Models Unit Tests branch calendar boundaries follow daylight saving and a shared instant`
- نجاح · L67 · `Reports Domain Models Unit Tests ProfitLossReport.calculate computes gross and net profit without floating point errors`
- نجاح · L91 · `Reports Domain Models Unit Tests LowStockAlertItem identifies out of stock and low stock thresholds`
- نجاح · L117 · `Reports Domain Models Unit Tests DailyClosingSummary.empty initializes zeroed financial metrics`

## [features/reports/reports_filters_operations_parity_test.dart](../../test/features/reports/reports_filters_operations_parity_test.dart) · 2

- نجاح · L395 · `combined filters align across all 6 reports and CSV export matches totals`
- نجاح · L483 · `cashier is denied profit report under strict capability enforcement`

## [features/reports/reports_screen_test.dart](../../test/features/reports/reports_screen_test.dart) · 3

- نجاح · L174 · `ReportsDashboardScreen renders tabs, filters and default daily closing view`
- نجاح · L174 · `Switching tabs displays respective report views`
- نجاح · L174 · `Export CSV sends a file to the destination and confirms saving`

## [features/returns/invoice_notes_section_test.dart](../../test/features/returns/invoice_notes_section_test.dart) · 2

- نجاح · L174 · `requires a reason and shows the saved note and history`
- نجاح · L174 · `cashier can see the note without a correction button`

## [features/returns/return_repository_test.dart](../../test/features/returns/return_repository_test.dart) · 18

- نجاح · L122 · `ReturnRepositoryImpl Integration Tests linked sale returns reject overcredits and refund exact net and tax across partial returns`
- نجاح · L173 · `ReturnRepositoryImpl Integration Tests linked purchase returns track their source and reject quantities beyond it`
- نجاح · L208 · `ReturnRepositoryImpl Integration Tests does not guess tax for a linked invoice with an unallocated header tax`
- نجاح · L229 · `ReturnRepositoryImpl Integration Tests a linked return cannot alter an invoice from another branch`
- نجاح · L255 · `ReturnRepositoryImpl Integration Tests sale cancellation reverses the signed historical carrying value`
- نجاح · L276 · `ReturnRepositoryImpl Integration Tests partial damaged return consumes its allocation and final return gets residual`
- نجاح · L329 · `ReturnRepositoryImpl Integration Tests cancellation leaves an invoice with a linked return intact`
- نجاح · L363 · `ReturnRepositoryImpl Integration Tests untracked returns do not create stock or movements`
- نجاح · L382 · `ReturnRepositoryImpl Integration Tests mixed scale sale return restores physical base quantity`
- نجاح · L422 · `ReturnRepositoryImpl Integration Tests purchase return exceeding stock rolls back`
- نجاح · L464 · `ReturnRepositoryImpl Integration Tests cancelling an untracked sale does not change stock`
- نجاح · L518 · `ReturnRepositoryImpl Integration Tests purchase cancellation reverses historic untracked movement using its scale`
- نجاح · L568 · `ReturnRepositoryImpl Integration Tests processSaleReturn with resaleable item restores stock and refunds cash`
- نجاح · L617 · `ReturnRepositoryImpl Integration Tests processSaleReturn with damaged item does NOT increase salable stock`
- نجاح · L657 · `ReturnRepositoryImpl Integration Tests processPurchaseReturn deducts stock and decreases supplier payable debt`
- نجاح · L696 · `ReturnRepositoryImpl Integration Tests cancelSaleInvoice sets status to cancelled and reverses inventory and payments`
- نجاح · L774 · `ReturnRepositoryImpl Integration Tests a cheaper replacement pays the walk-in the net difference once`
- نجاح · L818 · `ReturnRepositoryImpl Integration Tests a walk-in exchange links both documents and accepts the net cash difference`

## [features/returns/returns_cubit_test.dart](../../test/features/returns/returns_cubit_test.dart) · 3

- نجاح · L108 · `ReturnCubit Unit Tests loadForSale loads sale items and updates quantities`
- نجاح · L193 · `ExchangeCubit Unit Tests adds returned and replacement items, submits exchange successfully`
- نجاح · L221 · `ReturnsListCubit Unit Tests loadReturns populates list of return records`

## [features/returns/returns_domain_test.dart](../../test/features/returns/returns_domain_test.dart) · 7

- نجاح · L12 · `Returns Domain Models Unit Tests copy retains source sale line`
- نجاح · L21 · `Returns Domain Models Unit Tests ReturnItemRecord correctly calculates baseQuantity with multiplier`
- نجاح · L40 · `Returns Domain Models Unit Tests ReturnRecord stores financial and audit fields with zero-float precision`
- نجاح · L66 · `Returns Domain Models Unit Tests ExchangeCart calculates delta when replacement costs more (customer pays)`
- نجاح · L105 · `Returns Domain Models Unit Tests ExchangeCart calculates delta when replacement costs less (store refunds)`
- نجاح · L144 · `Returns Domain Models Unit Tests ExchangeCart detects even swap with zero variance`
- نجاح · L180 · `Returns Domain Models Unit Tests ReturnEnums correctly serialize and parse Arabic labels`

## [features/returns/returns_screen_test.dart](../../test/features/returns/returns_screen_test.dart) · 5

- نجاح · L174 · `Returns Presentation Screens Tests ReturnsListScreen renders header, filters and empty state`
- نجاح · L174 · `Returns Presentation Screens Tests ReturnFormScreen renders loaded sale items and refund options`
- نجاح · L174 · `Returns Presentation Screens Tests ExchangeScreen renders returned items and exchange sections`
- نجاح · L174 · `Returns Presentation Screens Tests SaleDetailScreen displays Return, Exchange, and Void action buttons`
- نجاح · L174 · `Returns Presentation Screens Tests owner previews and confirms a lower price from the invoice`

## [features/sales/pos_commercial_memory_and_documents_test.dart](../../test/features/sales/pos_commercial_memory_and_documents_test.dart) · 4

- نجاح · L123 · `last customer unit price is hinted without silent override and applied explicitly`
- نجاح · L162 · `camera barcode permission denied falls back gracefully while manual scan works`
- نجاح · L186 · `checkoutSale rejects PaymentMethod.cheque directly and pending cheque does not inflate cash or bank`
- نجاح · L291 · `BusinessDocumentService produces real A4/80mm PDFs, non-PII QR, ESC/POS, disconnected status, and read-only reprints`

## [features/sales/pos_cubit_test.dart](../../test/features/sales/pos_cubit_test.dart) · 13

- نجاح · L201 · `PosCubit Unit & Workflow Tests pages catalog and scans products beyond the first page`
- نجاح · L232 · `PosCubit Unit & Workflow Tests keeps the latest search when an earlier request finishes late`
- نجاح · L253 · `PosCubit Unit & Workflow Tests search does not cancel an in-progress scan`
- نجاح · L270 · `PosCubit Unit & Workflow Tests treats search wildcards literally and rejects ambiguous scans`
- نجاح · L295 · `PosCubit Unit & Workflow Tests filters categories and stays within the selected branch`
- نجاح · L319 · `PosCubit Unit & Workflow Tests initializes and resets to the branch walk-in customer`
- نجاح · L328 · `PosCubit Unit & Workflow Tests init loads catalog, customers, and default cash drawer`
- نجاح · L340 · `PosCubit Unit & Workflow Tests cart operations: add, increment, discount, remove, clear`
- نجاح · L369 · `PosCubit Unit & Workflow Tests scanBarcode adds item instantly by barcode`
- نجاح · L382 · `PosCubit Unit & Workflow Tests scans the local packaging barcode with its price and conversion`
- نجاح · L413 · `PosCubit Unit & Workflow Tests checkoutCash completes sale, calculates change, and updates drawer`
- نجاح · L435 · `PosCubit Unit & Workflow Tests checkoutCredit blocks general cash customer and succeeds for registered customer`
- نجاح · L457 · `PosCubit Unit & Workflow Tests checkoutSplit handles multi-payment (Cash + InstaPay)`

## [features/sales/pos_screen_test.dart](../../test/features/sales/pos_screen_test.dart) · 4

- نجاح · L174 · `POS Screen & Checkout Dialog Widget Tests navigate to POS, add product to cart, and checkout with cash`
- نجاح · L174 · `POS Screen & Checkout Dialog Widget Tests a cashier discount prompts for a manager PIN before posting`
- نجاح · L174 · `POS Screen & Checkout Dialog Widget Tests locking closes checkout and requires a new cart after sign-in`
- نجاح · L174 · `POS Screen & Checkout Dialog Widget Tests Sales list screen displays sales invoices and navigates to details`

## [features/sales/sale_repository_test.dart](../../test/features/sales/sale_repository_test.dart) · 11

- نجاح · L135 · `SaleRepositoryImpl Integration Tests posts mixed tax snapshots and quotes only posted net and tax for a return`
- نجاح · L172 · `SaleRepositoryImpl Integration Tests stores exact invoice discount shares and zero line tax at checkout`
- نجاح · L201 · `SaleRepositoryImpl Integration Tests rejects a fully paid sale for a customer from another branch`
- نجاح · L230 · `SaleRepositoryImpl Integration Tests requires actual payment for a walk-in sale even if its header claims paid`
- نجاح · L250 · `SaleRepositoryImpl Integration Tests rejects a payment account from another branch and rolls back the sale`
- نجاح · L278 · `SaleRepositoryImpl Integration Tests generateNextInvoiceNumber generates sequential padded invoice numbers`
- نجاح · L310 · `SaleRepositoryImpl Integration Tests checkoutSale deducts one whole meter from fractional stock, cash and audit`
- نجاح · L404 · `SaleRepositoryImpl Integration Tests overselling tracked stock leaves the invoice and stock untouched`
- نجاح · L448 · `SaleRepositoryImpl Integration Tests checkoutSale atomic execution: Partial Payment & Credit (آجل) updates customer debt`
- نجاح · L523 · `SaleRepositoryImpl Integration Tests checkoutSale atomic execution: Split Multi-Payment (Cash + InstaPay)`
- نجاح · L588 · `SaleRepositoryImpl Integration Tests getSales supports search query and customer filtering`

## [features/sales/sales_cubit_test.dart](../../test/features/sales/sales_cubit_test.dart) · 3

- نجاح · L162 · `SalesCubit Unit Tests loadSales loads invoices list with customer names`
- نجاح · L171 · `SalesCubit Unit Tests search filters invoices by invoice number or customer name`
- نجاح · L182 · `SalesCubit Unit Tests loadSaleDetails retrieves invoice, items and payments`

## [features/sales/sales_domain_test.dart](../../test/features/sales/sales_domain_test.dart) · 8

- نجاح · L46 · `Sales Domain Models & Cart Engine Unit Tests Cart starts empty with general cash customer`
- نجاح · L56 · `Sales Domain Models & Cart Engine Unit Tests Cart correctly computes subtotal for discrete products`
- نجاح · L69 · `Sales Domain Models & Cart Engine Unit Tests Cart correctly computes subtotal for fractional products without floats`
- نجاح · L83 · `Sales Domain Models & Cart Engine Unit Tests Adding same product with same unit increments quantity`
- نجاح · L102 · `Sales Domain Models & Cart Engine Unit Tests Cart supports packaging units multiplier (e.g. Box of 12)`
- نجاح · L126 · `Sales Domain Models & Cart Engine Unit Tests Cart applies line discounts and invoice discount accurately`
- نجاح · L144 · `Sales Domain Models & Cart Engine Unit Tests SaleInvoice evaluates payment status and credit debt accurately`
- نجاح · L188 · `Sales Domain Models & Cart Engine Unit Tests SalePayment and PaymentMethod provide localized Arabic names`

## [features/settings/settings_and_tax_test.dart](../../test/features/settings/settings_and_tax_test.dart) · 4

- نجاح · L116 · `owner saves settings with audit log and cashier is denied`
- نجاح · L175 · `currency change allowed before posting and blocked after first sale`
- نجاح · L212 · `exclusive and inclusive tax defaults apply to new drafts and exempt product stays exempt`
- نجاح · L262 · `changing tax settings after sale does not affect posted sale or partial return snapshot`

## [features/shifts/shift_cubit_test.dart](../../test/features/shifts/shift_cubit_test.dart) · 1

- نجاح · L52 · `ShiftCubit Tests loadActiveShift correctly detects no active shift, opens shift, and closes shift`

## [features/shifts/shift_repository_test.dart](../../test/features/shifts/shift_repository_test.dart) · 4

- نجاح · L88 · `ShiftRepositoryImpl & Money Transfers Tests can open a shift, prevents opening duplicate active shifts`
- نجاح · L117 · `ShiftRepositoryImpl & Money Transfers Tests pending reconciliation remains the active shift and blocks handoff`
- نجاح · L130 · `ShiftRepositoryImpl & Money Transfers Tests calculateShiftSummary aggregates cash sales, collections, disbursements, expenses and transfers`
- نجاح · L264 · `ShiftRepositoryImpl & Money Transfers Tests partyRepo.transferMoney atomically transfers funds between accounts`

## [features/shifts/shifts_domain_test.dart](../../test/features/shifts/shifts_domain_test.dart) · 2

- نجاح · L8 · `CashShift & ShiftSummary Domain Tests CashShift correctly reflects open/closed status and deficit/surplus/balanced`
- نجاح · L51 · `CashShift & ShiftSummary Domain Tests ShiftSummary correctly calculates expected cash with zero floating-point error`

## [features/shifts/shifts_screen_test.dart](../../test/features/shifts/shifts_screen_test.dart) · 1

- نجاح · L174 · `CashShiftScreen Widget Tests CashShiftScreen displays open shift form when no active shift exists`

## [features/sync/control_plane_client_test.dart](../../test/features/sync/control_plane_client_test.dart) · 3

- نجاح · L9 · `PiiSanitizer strips phone numbers, emails, PINs, bearer tokens, and forbidden keys`
- نجاح · L39 · `ServerCloudSyncClient fetches messages/flags and sends sanitized errors and deduplicated telemetry`
- نجاح · L136 · `OperatorControlCache persists feature flags and filters expired messages offline`

## [features/sync/posting_bundle_roundtrip_test.dart](../../test/features/sync/posting_bundle_roundtrip_test.dart) · 5

- نجاح · L332 · `a real gateway sale is pushed once and pulling it back never mutates the local ledger`
- نجاح · L393 · `an interruption before posting keeps the same bundle for reconnect`
- نجاح · L426 · `a lost acknowledgement keeps the same bundle identity for retry`
- نجاح · L457 · `unsupported versions fail permanently while gaps stay retryable`
- نجاح · L511 · `an out-of-order posting page advances only the posting cursor`

## [features/sync/server_cloud_sync_client_test.dart](../../test/features/sync/server_cloud_sync_client_test.dart) · 18

- نجاح · L29 · `ServerCloudSyncClient checkConnection reaches the health endpoint`
- نجاح · L42 · `ServerCloudSyncClient pushEvents returns one outcome per submitted event`
- نجاح · L62 · `ServerCloudSyncClient a missing or partial acknowledgement is an ambiguous failure`
- نجاح · L80 · `ServerCloudSyncClient posting bundles require authenticated transport and matching hash`
- نجاح · L106 · `ServerCloudSyncClient pushEvents splits large batches and acknowledges each`
- نجاح · L126 · `ServerCloudSyncClient pullDelta resumes from the after cursor and follows pages`
- نجاح · L158 · `ServerCloudSyncClient posting pulls request the posting scope explicitly`
- نجاح · L176 · `ServerCloudSyncClient a delta from the wrong scope is rejected`
- نجاح · L189 · `ServerCloudSyncClient server rejection codes are preserved for permanent failure`
- نجاح · L212 · `ServerCloudSyncClient a posting pull follows more than 200 events across pages`
- نجاح · L256 · `ServerCloudSyncClient a delta response without updates is rejected`
- نجاح · L269 · `ServerCloudSyncClient a server stuck on the same cursor does not loop forever`
- نجاح · L289 · `ServerCloudSyncClient device status is fetched only after an authenticated capability probe`
- نجاح · L340 · `ServerCloudSyncClient device status without bearer or capability returns null`
- نجاح · L375 · `ServerCloudSyncClient licence refresh returns token, device token and server time`
- نجاح · L401 · `ServerCloudSyncClient recovery intake requires capability, bearer, matching ack and hash`
- نجاح · L463 · `ServerCloudSyncClient pullDeltaPage requests one scoped page and parses its cursor`
- نجاح · L507 · `ServerCloudSyncClient fetchBranchWatermark requires restore_reconcile_v1 capability`

## [features/sync/sync_cubit_lifecycle_test.dart](../../test/features/sync/sync_cubit_lifecycle_test.dart) · 4

- نجاح · L74 · `newer connectivity stream update wins over initial check`
- نجاح · L82 · `partial push is an error and does not record successful sync`
- نجاح · L99 · `retry reserves the sync operation while failed events reset`
- نجاح · L115 · `closing during pending count lookup does not emit afterward`

## [features/sync/sync_cubit_test.dart](../../test/features/sync/sync_cubit_test.dart) · 6

- نجاح · L47 · `SyncCubit Unit Tests initial state has default values`
- نجاح · L56 · `SyncCubit Unit Tests updates isOnline when connectivity changes`
- نجاح · L68 · `SyncCubit Unit Tests updates pendingCount as outbox events are enqueued`
- نجاح · L85 · `SyncCubit Unit Tests sync() emits syncing then success on successful sync`
- نجاح · L106 · `SyncCubit Unit Tests sync() emits error when offline`
- نجاح · L118 · `SyncCubit Unit Tests retryFailed() resets failed events and runs sync`

## [features/sync/sync_domain_test.dart](../../test/features/sync/sync_domain_test.dart) · 4

- نجاح · L9 · `Sync Domain Models Unit Tests SyncEvent correctly serializes to and from JSON`
- نجاح · L34 · `Sync Domain Models Unit Tests SyncEvent fromEntry correctly parses SyncOutboxEntry`
- نجاح · L60 · `Sync Domain Models Unit Tests SyncPushResult and SyncSessionResult evaluate success metrics correctly`
- نجاح · L93 · `Sync Domain Models Unit Tests SyncRemoteUpdate parses remote delta update`

## [features/sync/sync_outbox_integration_test.dart](../../test/features/sync/sync_outbox_integration_test.dart) · 5

- نجاح · L106 · `Atomic Outbox Integration Tests checkoutSale enqueues a sale event into sync_outbox`
- نجاح · L192 · `Atomic Outbox Integration Tests saveCustomer enqueues customer events for insert and update`
- نجاح · L228 · `Atomic Outbox Integration Tests saveSupplier enqueues supplier events for insert and update`
- نجاح · L263 · `Atomic Outbox Integration Tests recordExpense enqueues expense event into sync_outbox`
- نجاح · L289 · `Atomic Outbox Integration Tests recordMovement enqueues stock_movement event into sync_outbox`

## [features/sync/sync_repository_test.dart](../../test/features/sync/sync_repository_test.dart) · 31

- نجاح · L148 · `SyncRepositoryImpl Tests app configuration leaves the outbox intact without a cloud service`
- نجاح · L172 · `SyncRepositoryImpl Tests sync refreshes the licence and stores fresh credentials`
- نجاح · L208 · `SyncRepositoryImpl Tests a failed licence refresh still delivers the committed outbox`
- نجاح · L235 · `SyncRepositoryImpl Tests a licence refresh rejects unsigned, wrong-device and owner licences while keeping the outbox flowing`
- نجاح · L340 · `SyncRepositoryImpl Tests a higher writer epoch from the same writer is accepted`
- نجاح · L387 · `SyncRepositoryImpl Tests a branch session only sends events belonging to that branch`
- نجاح · L423 · `SyncRepositoryImpl Tests an omitted acknowledgement preserves the event for retry`
- نجاح · L444 · `SyncRepositoryImpl Tests acknowledgements for a different merchant cannot change the outbox`
- نجاح · L481 · `SyncRepositoryImpl Tests an overlapping call does not resend an in-flight event`
- نجاح · L521 · `SyncRepositoryImpl Tests a lost response leaves the event eligible with its original identity`
- نجاح · L550 · `SyncRepositoryImpl Tests a failed pull batch rolls back earlier updates and reports failure`
- نجاح · L580 · `SyncRepositoryImpl Tests branch sync does not apply revocations outside its tenant or branch`
- نجاح · L605 · `SyncRepositoryImpl Tests a pull in one branch does not skip an older update in another`
- نجاح · L630 · `SyncRepositoryImpl Tests legacy sync keeps posting bundles pending even during forced sync`
- نجاح · L669 · `SyncRepositoryImpl Tests enqueueEvent successfully inserts pending event into outbox`
- نجاح · L694 · `SyncRepositoryImpl Tests watchPendingEventsCount emits updated counts`
- نجاح · L720 · `SyncRepositoryImpl Tests syncAll returns offline result when disconnected`
- نجاح · L742 · `SyncRepositoryImpl Tests syncAll pushes pending events and transitions them to synced`
- نجاح · L784 · `SyncRepositoryImpl Tests syncAll handles partial push failure and updates retryCount`
- نجاح · L840 · `SyncRepositoryImpl Tests syncAll marks event as failed when retryCount reaches 5`
- نجاح · L868 · `SyncRepositoryImpl Tests retryFailedEvents resets failed events to pending with retryCount 0`
- نجاح · L901 · `SyncRepositoryImpl Tests syncAll pulls and applies remote delta updates (user deactivation, product upsert, approval)`
- نجاح · L1034 · `a restarted session retries an abandoned event with its original ID`
- نجاح · L1081 · `pull cursor persistence the saved cursor resumes the next pull and persists per scope`
- نجاح · L1104 · `pull cursor persistence control and posting keep independent cursor scopes`
- نجاح · L1125 · `pull cursor persistence a posted sale pulled back does not mutate the ledger or fail`
- نجاح · L1166 · `pull cursor persistence a failed pull application does not advance the cursor`
- نجاح · L1205 · `A3 reconnect ordering and control plane reconnect applies trusted status, staff/policy control, licence, push, then posting pages in that order`
- نجاح · L1422 · `A3 reconnect ordering and control plane a mid-page error keeps earlier committed pages and does not advance the failed page cursor`
- نجاح · L1562 · `A3 reconnect ordering and control plane revoked devices and retired writer epochs deliver through the restricted recovery intake instead of the normal push path`
- نجاح · L1620 · `A3 reconnect ordering and control plane offline events of a disabled employee are retained and labelled certain or uncertain from the trusted sync reference`

## [features/sync/sync_widget_test.dart](../../test/features/sync/sync_widget_test.dart) · 8

- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests renders "متزامن" when state is healthy synced`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests initial state does not claim a completed sync`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests renders pending count badge when pending events exist`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests renders "مزامنة..." when state is syncing`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests renders "خطأ مزامنة" when state has error`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests closing the owner removes only the sync sheet`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests tapping badge opens SyncStatusSheet bottom sheet`
- نجاح · L174 · `SyncStatusBadge & SyncStatusSheet Widget Tests pending events from a revoked employee show the owner review mark and their revocation window`

## [widget_test.dart](../../test/widget_test.dart) · 6

- نجاح · L174 · `owner route uses the authenticated merchant and labels local data`
- نجاح · L174 · `a disabled employee session shows the approved revocation message with Lock Session and Switch User actions`
- نجاح · L174 · `activated home reuses its sync controller across layouts`
- نجاح · L174 · `home actions remain reachable at 320.0 with large RTL text`
- نجاح · L174 · `home actions remain reachable at 800.0 with large RTL text`
- نجاح · L174 · `home actions remain reachable at 1280.0 with large RTL text`

## [عقود البوابة](../../supabase/functions/gateway/contract_test.ts) · 36

- نجاح · OPTIONS answers the CORS preflight
- نجاح · unknown routes return 404
- نجاح · activation rejects incomplete requests before any RPC
- نجاح · device routes refuse missing or malformed tokens
- نجاح · health without a device token advertises no capabilities
- نجاح · health with a device token advertises scoped pulls
- نجاح · admin routes refuse anonymous callers
- نجاح · device tokens round-trip their merchant/branch/device/role/epoch binding
- نجاح · owner device tokens carry role owner with no writer binding
- نجاح · writer device tokens require a writer id and positive epoch
- نجاح · legacy device tokens without a role are treated as writers
- نجاح · owner device tokens cannot push operational bundles
- نجاح · a token cannot read a branch outside its claim
- نجاح · only control and posting pull scopes are accepted
- نجاح · an event id that disagrees with its payload is refused
- نجاح · legacy events are refused without being treated as bundles
- نجاح · a bundle from another device scope is refused
- نجاح · the licence payload is signed with the gateway P-256 key
- نجاح · the signing keyring rotates keys and embeds the active key id
- نجاح · an unknown active signing key id is refused
- نجاح · owner licences sign with null writer and zero epoch
- نجاح · writer licences require a writer id and positive epoch
- نجاح · activation rejects unsupported kinds before any RPC
- نجاح · activation requires kind and idempotency key
- نجاح · activation passes kind and idempotency to v2 and maps rejection statuses
- نجاح · activation success signs a role-aware licence and device token
- نجاح · licence refresh is role aware and refuses retired writers
- نجاح · health advertises control, status and recovery capabilities
- نجاح · device status route is scoped to the token device and role
- نجاح · recovery intake is writer-only and validates bundles before RPC
- نجاح · control delta scope reaches pull_delta with the verified branch
- نجاح · health advertises restore_reconcile_v1 and watermark enforces device scope
- نجاح · admin writer replace and recovery bundle routes enforce operator auth and inputs
- نجاح · owner decision inbox and pulse enforce writer vs owner vs admin boundaries
- نجاح · admin control plane v2 enforces production auth, AAL2 MFA, and 5-role RBAC
- نجاح · device sync messages, sanitized errors, feature flags, and telemetry reject PII
