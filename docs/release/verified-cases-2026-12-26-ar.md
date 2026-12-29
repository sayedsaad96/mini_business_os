# سجل التحقق بعد التنفيذ — 26 ديسمبر 2026

نجحت 849 حالة Flutter و38 حالة لبوابة الخادم. الأسماء من سجل التشغيل، واستُبعدت عمليات تحميل الملفات. الروابط تقود إلى مصادر الاختبارات في نسخة العمل وقت الفحص. راجع [تقرير التنفيذ](implementation-review-2026-12-26-ar.md) لنتائج Windows وSQL والقيود.

## [app/auth_navigation_flow_test.dart](../../test/app/auth_navigation_flow_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 1 | activating via UI signs in owner, opens /staff, and switches between /home and /owner | نجح |
| 2 | navigating to /owner while locked shows return-to-home actions and navigates back | نجح |
| 3 | navigating to /owner as cashier shows access denied with return-to-home button | نجح |
| 4 | home sign-in CTA opens StaffSwitchDialog with keypad ready and unlocks /home and /owner | نجح |

## [app/full_localization_no_overlap_test.dart](../../test/app/full_localization_no_overlap_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 5 | Pure-Dart localization helpers & exports Money.formatted and Currency labels react to AppLocaleState | نجح |
| 6 | Pure-Dart localization helpers & exports formatLocalizedDateTime avoids English AM/PM in Arabic mode | نجح |
| 7 | Pure-Dart localization helpers & exports domain enums return Arabic in ar and pure English in en | نجح |
| 8 | Pure-Dart localization helpers & exports CsvExportService emits pure Arabic in ar and pure English in en | نجح |
| 9 | Pure-Dart localization helpers & exports BusinessDocumentService produces valid English PDF and ESC/POS bytes without Arabic money symbol | نجح |
| 10 | Full app UI zero-overlap checks Home toggles ar -> en -> ar cleanly with zero language mixing including alerts & money | نجح |
| 11 | Full app UI zero-overlap checks all major routes render with zero Arabic leaks in English mode | نجح |

## [app/navigation_and_localization_test.dart](../../test/app/navigation_and_localization_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 12 | mobile renders bottom nav, + action FAB, more sheet and respects cashier permissions | نجح |
| 13 | desktop renders sidebar with settings and switches Arabic RTL to English LTR with persistence | نجح |
| 14 | desktop sidebar toggles visibility cleanly at wide and compact widths | نجح |

## [app/screens/merchant_home_screen_test.dart](../../test/app/screens/merchant_home_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 15 | home uses branch reports and displays inventory exceptions | نجح |

## [core/database/database_recovery_screen_test.dart](../../test/core/database/database_recovery_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 16 | an unknown legacy database opens recovery instead of activation | نجح |

## [core/database/database_test.dart](../../test/core/database/database_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 17 | AppDatabase Foundation Integration Tests can create and query merchant | نجح |
| 18 | AppDatabase Foundation Integration Tests can create and link branch and device | نجح |
| 19 | AppDatabase Foundation Integration Tests can create user with hashed PIN and query role | نجح |
| 20 | AppDatabase Foundation Integration Tests can write and query audit logs | نجح |

## [core/database/financial_tables_test.dart](../../test/core/database/financial_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 21 | Financial Database Tables Integration Tests can insert and retrieve ExpenseEntry with category and payment details | نجح |
| 22 | Financial Database Tables Integration Tests can insert and retrieve MoneyTransferEntry between two accounts | نجح |
| 23 | Financial Database Tables Integration Tests can insert, retrieve and update CashShiftEntry with reconciliation variance | نجح |

## [core/database/parties_tables_test.dart](../../test/core/database/parties_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 24 | Parties & Money Accounts Database Tables Integration Tests can insert and retrieve Customer with credit limit and balances | نجح |
| 25 | Parties & Money Accounts Database Tables Integration Tests can insert and retrieve Supplier with contact person and payables balance | نجح |
| 26 | Parties & Money Accounts Database Tables Integration Tests can insert and retrieve MoneyAccounts (Cash, Wallet, Bank) | نجح |
| 27 | Parties & Money Accounts Database Tables Integration Tests can insert and query PartyTransactions linking party and money account | نجح |

## [core/database/products_inventory_tables_test.dart](../../test/core/database/products_inventory_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 28 | Products and Inventory Drift Tables Integration Tests can create and query categories | نجح |
| 29 | Products and Inventory Drift Tables Integration Tests can create units with integer and fractional scales | نجح |
| 30 | Products and Inventory Drift Tables Integration Tests can insert product with base unit, packaging unit, and query linked records | نجح |
| 31 | Products and Inventory Drift Tables Integration Tests can maintain stock levels and append immutable stock movements | نجح |

## [core/database/purchase_cost_pool_test.dart](../../test/core/database/purchase_cost_pool_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 32 | replays fractional issue costs before calculating inventory credit | نجح |
| 33 | replays legacy correction rounding before a later receipt | نجح |

## [core/database/purchases_tables_test.dart](../../test/core/database/purchases_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 34 | Purchases Database Tables Integration Tests can insert and retrieve PurchaseEntry with financial fields and terms | نجح |
| 35 | Purchases Database Tables Integration Tests can insert and retrieve PurchaseItemEntry with MWA snapshots and packaging multiplier | نجح |
| 36 | Purchases Database Tables Integration Tests can insert and retrieve PurchasePaymentEntry | نجح |

## [core/database/returns_tables_test.dart](../../test/core/database/returns_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 37 | Returns & Cancellations Tables Integration Tests can insert and query a ReturnEntry with ReturnItemEntry rows | نجح |
| 38 | Returns & Cancellations Tables Integration Tests sales table supports cancellation status, reason and timestamp | نجح |
| 39 | Returns & Cancellations Tables Integration Tests purchases table supports cancellation status, reason and timestamp | نجح |

## [core/database/roles_approvals_tables_test.dart](../../test/core/database/roles_approvals_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 40 | Roles, Policy Limits & Approvals Database Tables Tests UsersTable supports branchId and user role persistence | نجح |
| 41 | Roles, Policy Limits & Approvals Database Tables Tests PolicyLimitsTable stores and retrieves role numeric thresholds | نجح |
| 42 | Roles, Policy Limits & Approvals Database Tables Tests ApprovalRequestsTable records audit logs of overrides | نجح |

## [core/database/sales_tables_test.dart](../../test/core/database/sales_tables_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 43 | Sales Database Tables Integration Tests can insert and retrieve SaleEntry with all financial fields | نجح |
| 44 | Sales Database Tables Integration Tests can insert and retrieve SaleItemEntry with price and cost snapshots | نجح |
| 45 | Sales Database Tables Integration Tests can insert and retrieve PaymentEntry linking sale to MoneyAccount | نجح |
| 46 | Sales Database Tables Integration Tests can query full invoice with items and payments | نجح |

## [core/database/schema_migration_test.dart](../../test/core/database/schema_migration_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 47 | v18 preserves previously posted price reductions | نجح |
| 48 | v19 preserves previously posted price reductions | نجح |
| 49 | v20 preserves previously posted price reductions | نجح |
| 50 | v21 preserves previously posted price reductions | نجح |
| 51 | v22 preserves previously posted price reductions | نجح |
| 52 | v23 preserves previously posted price reductions | نجح |
| 53 | v24 preserves previously posted price reductions | نجح |
| 54 | v25 preserves previously posted price reductions | نجح |
| 55 | v26 preserves previously posted price reductions | نجح |
| 56 | v27 preserves previously posted price reductions | نجح |
| 57 | v28 preserves previously posted price reductions | نجح |
| 58 | v29 preserves previously posted price reductions | نجح |
| 59 | v30 preserves previously posted price reductions | نجح |
| 60 | v31 preserves previously posted price reductions | نجح |
| 61 | v32 upgrade adds sync pull cursors without touching branch records | نجح |
| 62 | v36 upgrade adds merchant_settings and products.is_taxable default true without losing sales | نجح |
| 63 | v35 upgrade adds cloud decision binding columns without losing pending requests | نجح |
| 64 | v34 upgrade backfills explicit branch memberships and adds PIN rotation and overrides | نجح |
| 65 | v17 keeps existing note revisions when adding sale price credits | نجح |
| 66 | v16 keeps recorded line tax without guessing its historical rate | نجح |
| 67 | v15 preserves return history without fabricating its line tax | نجح |
| 68 | v14 preserves historical invoice lines without guessing tax or discount | نجح |
| 69 | v13 adds invoice revision history without replacing the approval schema | نجح |
| 70 | v12 upgrade keeps PIN cooldowns and historical approvals | نجح |
| 71 | v11 upgrade adds local attempt state without changing cheques or users | نجح |
| 72 | v10 upgrade adds an empty cheque table | نجح |
| 73 | v9 upgrade preserves unassigned catalog and legacy voucher | نجح |
| 74 | v4 scopes only products with unanimous branch evidence and preserves shared legacy units | نجح |
| 75 | v4 infers only unanimous valid typed party evidence | نجح |
| 76 | v8 assigns a sale-only product and retains its original invoice unit | نجح |
| 77 | upgrades v7 and enforces one walk-in per branch | نجح |
| 78 | upgrades v6 without changing existing balances | نجح |
| 79 | upgrades v4 and flags nonzero legacy stock for review | نجح |
| 80 | upgrades v5 with stock count tables and indexes | نجح |
| 81 | rejects an incomplete v5 schema without applying changes | نجح |
| 82 | rejects an incomplete v4 schema without applying changes | نجح |
| 83 | upgrades v3 atomically without changing queued legacy events | نجح |
| 84 | refuses to stamp an incomplete v3 database as migrated | نجح |
| 85 | repairs v2 stamped with early v1 shape and keeps a WAL snapshot | نجح |
| 86 | upgrades the early v1 schema and preserves merchant rows | نجح |
| 87 | upgrades the complete v1 schema without losing merchant rows | نجح |
| 88 | upgrades the complete v2 schema and preserves queued events | نجح |
| 89 | rolls back schema additions when foreign key validation fails | نجح |
| 90 | rejects existing version 0 without altering data | نجح |
| 91 | rejects existing version 999 without altering data | نجح |
| 92 | rejects unknown schema and preserves the original and snapshot | نجح |

## [core/database/sync_outbox_table_test.dart](../../test/core/database/sync_outbox_table_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 93 | SyncOutbox Table Database Integration Tests schemaVersion is 37 | نجح |
| 94 | SyncOutbox Table Database Integration Tests can insert, query pending, and update sync outbox events | نجح |
| 95 | SyncOutbox Table Database Integration Tests can record failed sync attempt with retryCount and lastError | نجح |

## [core/documents/business_document_service_test.dart](../../test/core/documents/business_document_service_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 96 | document text direction analysis isolates identifiers that carry digits, nothing else | نجح |
| 97 | document text direction analysis decides the reading direction from the first strong character | نجح |
| 98 | document text direction analysis splits an English sentence around its Arabic words | نجح |
| 99 | Arabic PDF documents embed the bundled Cairo faces only, bold included | نجح |
| 100 | Arabic PDF documents draw Arabic words shaped and read them right-to-left | نجح |
| 101 | Arabic PDF documents keep identifiers exactly as written inside Arabic sentences | نجح |
| 102 | Arabic PDF documents draw the bold total line with real Arabic glyphs | نجح |
| 103 | Arabic PDF documents stamp a cancelled document and draw a sales return | نجح |
| 104 | English PDF documents with Arabic names embed the bundled Cairo faces only | نجح |
| 105 | English PDF documents with Arabic names draw an Arabic business name shaped and right-to-left | نجح |
| 106 | English PDF documents with Arabic names keep the English label on the left of an Arabic party name | نجح |
| 107 | English PDF documents with Arabic names keep the amount on the right of an Arabic line name | نجح |
| 108 | English PDF documents with Arabic names lay a Latin-first name out left-to-right with its Arabic word | نجح |
| 109 | English PDF documents with Arabic names keep identifiers intact in the Arabic notes of an English page | نجح |

## [core/money/invoice_tax_test.dart](../../test/core/money/invoice_tax_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 110 | mixed tax applies the entire discount before calculating tax | نجح |
| 111 | an unconfigured invoice keeps legacy pricing and rejects invalid explicit rates | نجح |

## [core/money/money_test.dart](../../test/core/money/money_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 112 | Money Value Object creates Money from minor units | نجح |
| 113 | Money Value Object creates Money from major amount safely | نجح |
| 114 | Money Value Object value equality | نجح |
| 115 | Money Value Object addition and subtraction with same currency | نجح |
| 116 | Money Value Object throws ArgumentError on arithmetic with different currencies | نجح |
| 117 | Money Value Object multiplication by integer factor | نجح |
| 118 | Money Value Object percentage discount calculation using basis points | نجح |
| 119 | Money Value Object comparisons and status checks | نجح |
| 120 | Money Value Object formats English and Arabic amounts correctly | نجح |

## [core/posting/canonical_json_test.dart](../../test/core/posting/canonical_json_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 121 | canonical JSON sorts nested keys and preserves list order | نجح |
| 122 | the posting bundle fingerprint matches the Postgres contract fixture | نجح |

## [core/posting/posting_gateway_test.dart](../../test/core/posting/posting_gateway_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 123 | retries return durable receipt and reject changed requests | نجح |
| 124 | a committed event reports its action once; replays and rejections do not | نجح |
| 125 | retry after reopening returns the original receipt | نجح |
| 126 | rejects inactive scope before applying | نجح |
| 127 | rejects unscoped staff and viewer roles | نجح |
| 128 | writes bundle hash from canonical effects and scope | نجح |
| 129 | parallel allocations within one posting get distinct numbers | نجح |
| 130 | rolls back effects and allocations on failure | نجح |
| 131 | rolls back invoice and receipt when audit_logs insert fails | نجح |
| 132 | rolls back invoice and receipt when sync_outbox insert fails | نجح |
| 133 | concurrent postings allocate distinct numbers | نجح |
| 134 | branch membership a member of a second branch posts there and retries return one receipt | نجح |
| 135 | branch membership the primary branch stays available beside the extra membership | نجح |
| 136 | branch membership a branch the member was never assigned stays closed | نجح |
| 137 | branch membership withdrawing the membership closes the second branch again | نجح |
| 138 | branch membership a membership under another merchant never grants access | نجح |
| 139 | branch membership a member whose primary branch differs from every device branch is refused | نجح |

## [core/quantity/quantity_input_test.dart](../../test/core/quantity/quantity_input_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 140 | parses Arabic and Latin decimals exactly at the unit scale | نجح |
| 141 | rejects fractions that the unit cannot represent | نجح |

## [core/quantity/quantity_test.dart](../../test/core/quantity/quantity_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 142 | exact rescaling converts one meter to 1000 raw units | نجح |
| 143 | exact rescaling applies packaging before testing base-unit precision | نجح |
| 144 | exact rescaling rejects a fractional piece and invalid target scale | نجح |
| 145 | exact rescaling rejects results outside the signed integer range | نجح |
| 146 | Quantity Value Object creates integer quantity (piece/unit) | نجح |
| 147 | Quantity Value Object creates fractional quantity safely (e.g. 49.525 meters) | نجح |
| 148 | Quantity Value Object value equality with same scale | نجح |
| 149 | Quantity Value Object value equality with different scales (equivalent quantities) | نجح |
| 150 | Quantity Value Object addition and subtraction with same scale | نجح |
| 151 | Quantity Value Object addition across different scales auto-normalizes to higher precision | نجح |
| 152 | Quantity Value Object multiplication by integer factor | نجح |
| 153 | Quantity Value Object convert to target scale | نجح |
| 154 | Quantity Value Object formatting in Arabic and English with unit name | نجح |

## [core/quantity/stock_valuation_test.dart](../../test/core/quantity/stock_valuation_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 155 | preserves fractional piastre pack cost | نجح |
| 156 | rounds half up and consumes the last residual | نجح |
| 157 | rejects invalid balances and issues | نجح |

## [core/raster_esc_pos_receipt_builder_test.dart](../../test/core/raster_esc_pos_receipt_builder_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 158 | renders Arabic receipt text as ESC/POS raster data | نجح |

## [core/tcp_receipt_printer_service_test.dart](../../test/core/tcp_receipt_printer_service_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 159 | sends the exact receipt bytes to a TCP printer | نجح |
| 160 | reports a missing printer configuration | نجح |
| 161 | reports an offline printer without claiming success | نجح |

## [features/activation/activation_client_test.dart](../../test/features/activation/activation_client_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 162 | ActivationRegistration parses the server payload and keeps server identities verbatim | نجح |
| 163 | ActivationRegistration parses an owner pairing registration without a writer binding | نجح |
| 164 | ActivationRegistration rejects writer registrations without an epoch or writer identity | نجح |
| 165 | ActivationRegistration rejects payloads missing required identity fields | نجح |
| 166 | ActivationRegistration rejects payloads without an entitlement expiry | نجح |
| 167 | HttpActivationClient contract sends the redemption request and returns the registration | نجح |
| 168 | HttpActivationClient contract derives the code kind from its prefix and honours explicit overrides | نجح |
| 169 | HttpActivationClient contract derives a stable device-bound idempotency key across retries | نجح |
| 170 | HttpActivationClient contract a consumed or expired code surfaces as a server rejection | نجح |
| 171 | HttpActivationClient contract a retry of the same device returns the original registration | نجح |
| 172 | ActivationRepositoryImpl production redemption server redemption persists server-issued identities atomically | نجح |
| 173 | ActivationRepositoryImpl production redemption a second device with the same code activates its own database rows | نجح |
| 174 | ActivationRepositoryImpl production redemption an already activated device refuses redemption without a server call | نجح |
| 175 | ActivationRepositoryImpl production redemption a failed redemption leaves no partial rows behind | نجح |
| 176 | ActivationRepositoryImpl production redemption a retry after a lost response reuses the same device-bound idempotency key | نجح |
| 177 | ActivationRepositoryImpl production redemption owner pairing persists the owner device role without a writer binding | نجح |
| 178 | ActivationRepositoryImpl production redemption two-step owner pairing authorizes with server without PIN before local enrollment | نجح |

## [features/activation/activation_cubit_test.dart](../../test/features/activation/activation_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 179 | ActivationCubit initial state is ActivationInitial with default values | نجح |
| 180 | ActivationCubit checkStatus emits ActivationInitial when unactivated | نجح |
| 181 | ActivationCubit activate emits Loading then Success on valid code | نجح |
| 182 | ActivationCubit activate emits Loading then Failure on invalid code | نجح |
| 183 | ActivationCubit activation failures do not echo the submitted code or PIN | نجح |

## [features/activation/activation_payload_test.dart](../../test/features/activation/activation_payload_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 184 | ActivationPayload & BusinessPreset Domain Models BusinessPreset defines correct properties and localized names | نجح |
| 185 | ActivationPayload & BusinessPreset Domain Models parses garment supplies demo activation code | نجح |
| 186 | ActivationPayload & BusinessPreset Domain Models parses supermarket demo activation code | نجح |
| 187 | ActivationPayload & BusinessPreset Domain Models a known demo accepts a preset override | نجح |
| 188 | ActivationPayload & BusinessPreset Domain Models throws on empty or invalid short code | نجح |

## [features/activation/activation_repository_test.dart](../../test/features/activation/activation_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 189 | ActivationRepositoryImpl demo storage is separated from existing production files and credentials | نجح |
| 190 | ActivationRepositoryImpl production activation refuses unprovisioned redemption but reads real devices | نجح |
| 191 | ActivationRepositoryImpl initially reports unactivated device | نجح |
| 192 | ActivationRepositoryImpl activates device and persists merchant, branch, device and audit log atomically | نجح |
| 193 | ActivationRepositoryImpl enrolls the owner with a branch-bound PIN | نجح |
| 194 | ActivationRepositoryImpl rejects the default owner PIN without activating | نجح |
| 195 | ActivationRepositoryImpl repeated activation preserves the original device and owner | نجح |
| 196 | ActivationRepositoryImpl fails closed when more than one device is active | نجح |
| 197 | ActivationRepositoryImpl custom preset overrides default when activating | نجح |
| 198 | ActivationRepositoryImpl operating scope is selected from the active device | نجح |
| 199 | ActivationRepositoryImpl fails on invalid activation code without modifying DB | نجح |
| 200 | ActivationRepositoryImpl an unrecognized code cannot create a local business or owner | نجح |

## [features/activation/activation_screen_test.dart](../../test/features/activation/activation_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 201 | ActivationScreen Widget & Flow Tests unactivated device opens ActivationScreen with presets and code input | نجح |
| 202 | ActivationScreen Widget & Flow Tests production activation shows unavailable status without demo inputs | نجح |
| 203 | ActivationScreen Widget & Flow Tests a nonactivated production build blocks direct business routes | نجح |
| 204 | ActivationScreen Widget & Flow Tests can activate device and navigate to Merchant Home | نجح |

## [features/activation/device_licence_test.dart](../../test/features/activation/device_licence_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 205 | DeviceLicenceVerifier accepts a correctly signed licence and exposes its payload | نجح |
| 206 | DeviceLicenceVerifier rejects a tampered payload | نجح |
| 207 | DeviceLicenceVerifier rejects a signature from another key | نجح |
| 208 | DeviceLicenceVerifier refuses use after the offline grace deadline | نجح |
| 209 | DeviceLicenceVerifier refuses a suspended subscription inside the paid period | نجح |
| 210 | DeviceLicenceVerifier refuses a device clock rolled back before issuance | نجح |
| 211 | DeviceLicenceVerifier parses an owner pairing licence without a writer binding | نجح |
| 212 | DeviceLicenceVerifier rejects writer licences with invalid writer bindings | نجح |
| 213 | DeviceLicenceVerifier keyring verifies tokens from any configured key using key_id | نجح |
| 214 | DeviceLicenceVerifier keyring rejects unknown, missing or malformed key ids | نجح |
| 215 | DeviceLicenceVerifier legacy token without key_id uses the single-key default | نجح |
| 216 | DeviceLicenceVerifier a token signed by a removed key is rejected after rotation | نجح |
| 217 | DeviceLicenceVerifier parse rejects malformed tokens | نجح |
| 218 | activation licence storage a valid licence is stored as production credentials | نجح |
| 219 | activation licence storage a licence for another device refuses activation entirely | نجح |
| 220 | activation licence storage a missing licence refuses activation when a verifier is set | نجح |
| 221 | activation licence storage a signed licence refuses activation when no verifier is configured | نجح |
| 222 | posting authorizer licence enforcement a usable licence supplies its writer epoch | نجح |
| 223 | posting authorizer licence enforcement an expired grace refuses new postings | نجح |
| 224 | posting authorizer licence enforcement a suspended licence refuses new postings | نجح |
| 225 | posting authorizer licence enforcement a production device without a licence refuses postings | نجح |
| 226 | posting authorizer licence enforcement a tampered licence refuses postings | نجح |
| 227 | posting authorizer licence enforcement demo devices without credentials keep epoch 1 | نجح |
| 228 | posting authorizer licence enforcement an owner pairing device refuses operational postings | نجح |
| 229 | posting authorizer licence enforcement a cleared production-pinned device stays restricted | نجح |
| 230 | posting authorizer licence enforcement a pinned device without a verification key refuses postings | نجح |
| 231 | posting authorizer licence enforcement a licence bound to another branch or device refuses postings | نجح |
| 232 | posting authorizer licence enforcement a rolled-back device clock refuses postings | نجح |
| 233 | posting authorizer licence enforcement a disabled staff member refuses postings with the approved message while reads stay available | نجح |
| 234 | posting authorizer licence enforcement trusted device status, epoch, entitlement and clock references gate new postings | نجح |
| 235 | secure licence store demo/production isolation production pinning survives clearing or corrupting credentials | نجح |
| 236 | secure licence store demo/production isolation demo storage is isolated from production credentials | نجح |
| 237 | secure licence store demo/production isolation demo mode is unaffected by production credentials on disk | نجح |

## [features/auth/approval_service_test.dart](../../test/features/auth/approval_service_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 238 | ApprovalService Evaluation Logic Tests Solo Operator Rule: Owner is ALWAYS allowed without prompting approval | نجح |
| 239 | ApprovalService Evaluation Logic Tests Cashier discount within limit is Allowed without approval | نجح |
| 240 | ApprovalService Evaluation Logic Tests Cashier discount above limit Requires Manager approval | نجح |
| 241 | ApprovalService Evaluation Logic Tests Cashier refund exceeding 500 EGP Requires Manager approval | نجح |
| 242 | ApprovalService Evaluation Logic Tests Cashier invoice cancellation requires manager approval | نجح |

## [features/auth/pin_attempts_test.dart](../../test/features/auth/pin_attempts_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 243 | failed login attempts persist after closing and reopening SQLite | نجح |
| 244 | manager and owner reviews share the durable branch attempt limit | نجح |
| 245 | unlock and sign-in share cooldown, which grows and resets after success | نجح |
| 246 | portable backup omits local attempt state and restore preserves it | نجح |

## [features/auth/posting_authorization_test.dart](../../test/features/auth/posting_authorization_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 247 | checkout requires an authenticated staff session inside the repository | نجح |
| 248 | party openings require a writable branch and post the opening ledger atomically | نجح |
| 249 | changing branch time requires its owner and records the setting | نجح |
| 250 | a cashier cannot credit a customer return above the refund limit without approval | نجح |
| 251 | a cash refund requires the operator shift and records the ledger attribution | نجح |
| 252 | exchange first clears source debt and posts the same net collection only once | نجح |
| 253 | cashier requires approval to void an invoice | نجح |
| 254 | expense above cashier limit leaves the expense and ledger untouched | نجح |
| 255 | expense approval is exact and rolls back with a failed account movement | نجح |
| 256 | expense roles enforce an inclusive limit and require owner above the manager cap | نجح |
| 257 | revising the expense policy invalidates an unspent approval | نجح |
| 258 | shift variance checks allow the owner to reconcile a legacy unassigned drawer | نجح |
| 259 | shift variance limit is inclusive and applies to surplus | نجح |
| 260 | shift variance requires an authenticated matching approval and freezes the drawer | نجح |
| 261 | opening a shift binds it to the current operator and allows a cash expense | نجح |
| 262 | cash expense requires the active employee shift even when the drawer has a balance | نجح |
| 263 | cashier cannot post a discount above policy without approval | نجح |
| 264 | approval binds the exact sale, actor, payload and a single posting | نجح |
| 265 | an approval binds the explicit tax rate even when both rates round to zero | نجح |
| 266 | lowering a catalog price cannot bypass the discount cap | نجح |
| 267 | switching back to the same cashier invalidates an unused approval | نجح |
| 268 | sale note revisions retain the posted sale, payments and allocations | نجح |
| 269 | sale price correction reduces verified debt and keeps settled payments | نجح |
| 270 | a scheduled sale credit reduces the latest unpaid installments without rewriting payments | نجح |
| 271 | bank refund on a scheduled sale closes the due installments and releases only paid excess | نجح |
| 272 | a fully settled purchase schedule can carry the price difference to the supplier account | نجح |
| 273 | a supplier cheque reversal restores scheduled debt after a price credit and backup | نجح |
| 274 | purchase installment credit verifies the schedule and binds owner approval to its dates | نجح |
| 275 | invoice preview shows the installment due date and reduced amount | نجح |
| 276 | a verified sale paid at checkout can be credited once to a named customer | نجح |
| 277 | sale correction applies to debt first and releases only excess voucher allocations | نجح |
| 278 | bank price refund pays only the verified excess and does not credit it to the customer | نجح |
| 279 | cash price refund applies to debt first and follows an approved drawer shift | نجح |
| 280 | price correction keeps the excess on account when a cleared cheque can be reversed | نجح |
| 281 | owner chooses a bank account for the price refund from invoice details | نجح |
| 282 | a paid invoice header alone cannot justify customer balance credit | نجح |
| 283 | owner explicitly adds a fully paid sale reduction to the customer account | نجح |
| 284 | manager credit requires owner approval for the current outstanding balance | نجح |
| 285 | fully paid purchase reduction becomes verified supplier credit and revalues stock once | نجح |
| 286 | verified purchase excess received into the bank revalues stock and settles supplier credit once | نجح |
| 287 | supplier cash refund settles verified excess, releases the voucher and adds to the open shift | نجح |
| 288 | approved supplier credit leaves only the released voucher amount unapplied | نجح |
| 289 | purchase price credit reduces supplier debt and revalues unissued stock once | نجح |
| 290 | purchase price credit posts the stock and sold-cost shares after 1 sales | نجح |
| 291 | purchase price credit posts the stock and sold-cost shares after 2 sales | نجح |
| 292 | purchase credit after a later receipt preserves replacement stock and historic sales | نجح |
| 293 | purchase price credit follows weighted average through overlapping receipts | نجح |
| 294 | resaleable return retains original cost and reverses weighted purchase credit | نجح |
| 295 | owner reconciles a historical return credit once across backup restore | نجح |
| 296 | historical partial return credit preserves aggregate rounding after a later return with a native adjustment | نجح |
| 297 | historical partial return credit preserves aggregate rounding after a later return with a historical adjustment | نجح |
| 298 | owner reconciles historical return credit after a replacement purchase | نجح |
| 299 | partial resaleable returns each reverse their share of purchase credit | نجح |
| 300 | a backdated sale amid overlapping receipts blocks a price credit | نجح |
| 301 | a backdated replacement sale needs stock history review | نجح |
| 302 | sold stock cannot be assigned to the purchase after an intervening adjustment | نجح |
| 303 | stock issued after preview invalidates owner approval for the purchase credit | نجح |
| 304 | owner previews and confirms a purchase credit from invoice details | نجح |
| 305 | owner explicitly records the difference on a paid purchase in the supplier account | نجح |
| 306 | owner selects the receiving bank for a paid purchase refund | نجح |
| 307 | corrections enforce scope and role and protect revised purchases from voiding | نجح |
| 308 | backup restore preserves revision history and rejects broken links | نجح |
| 309 | only the current owner can restore a backup and it excludes unused approvals | نجح |
| 310 | expired and revised policy approvals leave no postings | نجح |
| 311 | a failed sale rolls back approval consumption, allowing a retry | نجح |
| 312 | manager limit and emergency reason are enforced inside the approval service | نجح |
| 313 | a Viewer and a cashier without the correct branch cannot post a sale | نجح |
| 314 | checkout attaches the verified worker and device, including after rejected identity mismatches | نجح |
| 315 | locking during a gateway write rolls back the document and outbox | نجح |
| 316 | manager PIN review is scoped and preserves the cashier session | نجح |
| 317 | staff PIN changes require an unlocked owner from the same branch | نجح |
| 318 | money protection boundaries a transfer during restore reconciliation is refused without moving funds | نجح |
| 319 | money protection boundaries a transfer after the device licence expired is refused without moving funds | نجح |
| 320 | money protection boundaries a transfer from an owner pairing device is refused without moving funds | نجح |
| 321 | money protection boundaries a cashier cannot transfer funds | نجح |
| 322 | money protection boundaries a transfer requires a signed-in staff session | نجح |
| 323 | money protection boundaries a healthy transfer posts two equal opposite legs once with the real actor and one event | نجح |
| 324 | money protection boundaries a customer receipt during restore reconciliation is refused without moving funds | نجح |
| 325 | money protection boundaries a customer receipt posts once with the real actor and one event | نجح |
| 326 | money protection boundaries a cashier may register and clear a customer cheque but never a supplier cheque | نجح |
| 327 | money protection boundaries a funded new money account is one posting and an unfunded one is a plain write | نجح |
| 328 | money protection boundaries stock changes pass the same gates as money postings | نجح |
| 329 | money protection boundaries a cashier purchase receipt is refused without touching stock, supplier or cash | نجح |
| 330 | money protection boundaries every role gets the same purchase answer from the screen rule and the repository | نجح |
| 331 | money protection boundaries posting actions follow the capability matrix for every role | نجح |

## [features/auth/role_capability_matrix_test.dart](../../test/features/auth/role_capability_matrix_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 332 | explicit capability matrix allows and denies all 29 capabilities across 5 roles | نجح |
| 333 | repositories fail closed when locked, wrong role, or wrong branch | نجح |
| 334 | explicit multi-branch memberships grant assigned branches and deny unassigned or null branch | نجح |
| 335 | temporary PIN blocks capabilities and posting until rotated without reuse | نجح |
| 336 | per-employee policy override supersedes role defaults and Solo Owner rule holds | نجح |
| 337 | reports screen hides export and profit tab for viewer and denies locked state | نجح |

## [features/auth/roles_approvals_domain_test.dart](../../test/features/auth/roles_approvals_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 338 | Roles & Approvals Domain Unit Tests UserRole provides correct Arabic labels and authority hierarchy | نجح |
| 339 | Roles & Approvals Domain Unit Tests PolicyLimit.defaultsFor assigns appropriate thresholds per role | نجح |
| 340 | Roles & Approvals Domain Unit Tests ApprovalAction formats value display correctly for percentage and currency | نجح |
| 341 | Roles & Approvals Domain Unit Tests ApprovalEvaluationResult states represent Allowed, Required, and Blocked | نجح |
| 342 | Roles & Approvals Domain Unit Tests UserProfile reflects active status and branch assignment | نجح |

## [features/auth/roles_approvals_screen_test.dart](../../test/features/auth/roles_approvals_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 343 | Roles & Approvals Presentation Screens & Dialogs Tests StaffManagementScreen renders team list and add button | نجح |
| 344 | Roles & Approvals Presentation Screens & Dialogs Tests owner selects a fresh role and PIN for pending staff | نجح |
| 345 | Roles & Approvals Presentation Screens & Dialogs Tests PolicySettingsScreen renders limit configuration fields | نجح |
| 346 | Roles & Approvals Presentation Screens & Dialogs Tests ApprovalAuditScreen renders log history and filter chips | نجح |
| 347 | Roles & Approvals Presentation Screens & Dialogs Tests ManagerOverrideDialog renders exception details and handles approval | نجح |
| 348 | Roles & Approvals Presentation Screens & Dialogs Tests staff, policy, and audit screens self-provide cubits when opened standalone | نجح |

## [features/auth/staff_cubit_test.dart](../../test/features/auth/staff_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 349 | StaffAuthCubit & StaffManagementCubit Tests StaffAuthCubit switches user successfully with valid PIN | نجح |
| 350 | StaffAuthCubit & StaffManagementCubit Tests staff login and unlock show the remaining cooldown | نجح |
| 351 | StaffAuthCubit & StaffManagementCubit Tests StaffManagementCubit loads and creates team members | نجح |

## [features/auth/staff_pin_credentials_test.dart](../../test/features/auth/staff_pin_credentials_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 352 | Argon2id authenticates only the enrolled PIN on its installation and identity | نجح |
| 353 | an unverified secure-storage write cannot create a PIN verifier | نجح |

## [features/auth/staff_repository_test.dart](../../test/features/auth/staff_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 354 | StaffRepositoryImpl Integration Tests employees with the same PIN get different stored verifiers | نجح |
| 355 | StaffRepositoryImpl Integration Tests only correct proof upgrades a legacy PIN and preserves the user | نجح |
| 356 | StaffRepositoryImpl Integration Tests PIN login creates a scoped session and lock removes it | نجح |
| 357 | StaffRepositoryImpl Integration Tests createStaffMember securely hashes PIN and inserts user | نجح |
| 358 | StaffRepositoryImpl Integration Tests verifyAnyManagerOrOwnerPin finds approving manager PIN | نجح |
| 359 | StaffRepositoryImpl Integration Tests getStaffMembers filters by branch and active status | نجح |

## [features/backup/backup_cubit_test.dart](../../test/features/backup/backup_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 360 | BackupCubit Unit Tests initial state has idle status and empty history | نجح |
| 361 | BackupCubit Unit Tests loadBackupsHistory updates backupsHistory | نجح |
| 362 | BackupCubit Unit Tests createBackup creates package and emits success | نجح |
| 363 | BackupCubit Unit Tests createBackup emits error status on failure | نجح |
| 364 | BackupCubit Unit Tests inspectBackupPayload sets activePackage and validation on success | نجح |
| 365 | BackupCubit Unit Tests restoreFromActivePackage creates safety snapshot and restores | نجح |
| 366 | BackupCubit Unit Tests restoreFromActivePackage rejects invalid validation without forceOverride | نجح |
| 367 | BackupCubit Unit Tests passes branch and passphrase to inspection | نجح |
| 368 | BackupCubit Unit Tests invalid inspection clears previously selected package | نجح |
| 369 | BackupCubit Unit Tests clearInspected resets activePackage and sets status to idle | نجح |

## [features/backup/backup_domain_test.dart](../../test/features/backup/backup_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 370 | Backup Domain Models Unit Tests BackupManifest serializes and deserializes accurately | نجح |
| 371 | Backup Domain Models Unit Tests BackupPackage computes valid SHA-256 and detects tampering | نجح |
| 372 | Backup Domain Models Unit Tests BackupValidationResult validates matching merchant and integrity correctly | نجح |

## [features/backup/backup_repository_test.dart](../../test/features/backup/backup_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 373 | staff backups omit verifiers and keep current local access on restore | نجح |
| 374 | staff restored without a PIN cannot use routine activation or reset | نجح |
| 375 | branch owner reenrolls the same staff ID with a fresh PIN and explicitly selected role | نجح |
| 376 | locking the owner session during restore rolls back the snapshot | نجح |
| 377 | a portable staff backup cannot register a replacement device | نجح |
| 378 | round trips cheques and rejects invalid ownership atomically | نجح |
| 379 | BackupRepositoryImpl Integration Tests branch timezones survive restore and pre-timezone backups use Cairo | نجح |
| 380 | BackupRepositoryImpl Integration Tests round trips payment schedules and allocations including releases | نجح |
| 381 | BackupRepositoryImpl Integration Tests restores v8 catalog ownership from history and retains it in a current backup | نجح |
| 382 | BackupRepositoryImpl Integration Tests rejects an active count without its stock lock atomically | نجح |
| 383 | BackupRepositoryImpl Integration Tests round trips active stock counts and large quantities | نجح |
| 384 | BackupRepositoryImpl Integration Tests creates backup package with accurate manifest, counts and checksum | نجح |
| 385 | BackupRepositoryImpl Integration Tests saves backup package to file and inspects payload correctly | نجح |
| 386 | BackupRepositoryImpl Integration Tests restores database state with 100% fidelity across tables | نجح |
| 387 | BackupRepositoryImpl Integration Tests backups retain scoped invoice line amounts and restore v14 amounts as unknown | نجح |
| 388 | BackupRepositoryImpl Integration Tests round trips movements and clears them for a v6 backup | نجح |
| 389 | BackupRepositoryImpl Integration Tests restores v4 stock without inventing historical carrying value | نجح |
| 390 | BackupRepositoryImpl Integration Tests restores v7 party ownership from branch evidence | نجح |
| 391 | BackupRepositoryImpl Integration Tests preserves accounting-precision values through the backup JSON | نجح |
| 392 | BackupRepositoryImpl Integration Tests corrupted checksum throws exception and rolls back without altering DB | نجح |

## [features/backup/backup_screen_test.dart](../../test/features/backup/backup_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 393 | BackupRecoveryScreen Widget Tests renders header, security status, action buttons and empty history | نجح |
| 394 | BackupRecoveryScreen Widget Tests tapping create backup button initiates backup creation and displays success | نجح |
| 395 | BackupRecoveryScreen Widget Tests tapping import button opens import input dialog | نجح |
| 396 | BackupInspectDialog & RestoreConfirmDialog Widget Tests BackupInspectDialog displays metadata, integrity badge, and counts | نجح |
| 397 | BackupInspectDialog & RestoreConfirmDialog Widget Tests RestoreConfirmDialog displays destructive warning and triggers confirmation | نجح |

## [features/backup/restore_reconciliation_test.dart](../../test/features/backup/restore_reconciliation_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 398 | exports posting state and protects it against a stale restore | نجح |
| 399 | a missing table or a second tenant prevents any live replacement | نجح |
| 400 | saving the same snapshot twice preserves two distinct encrypted files | نجح |
| 401 | A4 cloud restore reconciliation rejects wrong branch, wrong passphrase, and corrupt encrypted payload | نجح |
| 402 | A4 cloud restore reconciliation manifest captures active device, writer epoch, and last sequence | نجح |
| 403 | A4 cloud restore reconciliation cloud-linked restore enforces read-only gate until online reconciliation deduplicates, advances counters, and unlocks posting | نجح |
| 404 | A4 cloud restore reconciliation payload hash conflict during reconciliation keeps read-only gate locked | نجح |
| 405 | A4 cloud restore reconciliation retired writer stays locked after restore and routes outbox to quarantine recovery | نجح |
| 406 | A4 cloud restore reconciliation a server-only event keeps the restore read-only gate closed across retries | نجح |
| 407 | A4 cloud restore reconciliation matching the missing event locally unlocks once without repeating effects | نجح |
| 408 | A4 cloud restore reconciliation a branch log split across pages is matched on every page before unlocking | نجح |
| 409 | A4 cloud restore reconciliation a disconnect in the middle of the pull keeps the gate and retries | نجح |
| 410 | A4 cloud restore reconciliation restored history can span more than 50 unique pages | نجح |
| 411 | A4 cloud restore reconciliation a repeated event on a new page keeps the gate closed | نجح |
| 412 | A4 cloud restore reconciliation a fetched log that stops before the server watermark keeps the gate | نجح |

## [features/expenses/expense_cubits_test.dart](../../test/features/expenses/expense_cubits_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 413 | ExpenseFormCubit & ExpensesListCubit Tests ExpenseFormCubit loads accounts and successfully submits an expense | نجح |
| 414 | ExpenseFormCubit & ExpensesListCubit Tests receipt customer list excludes the branch walk-in | نجح |
| 415 | ExpenseFormCubit & ExpensesListCubit Tests ReceiptVoucherCubit loads customers, selects customer and records collection | نجح |
| 416 | ExpenseFormCubit & ExpensesListCubit Tests DisbursementVoucherCubit loads suppliers, selects supplier and records payment | نجح |

## [features/expenses/expense_repository_test.dart](../../test/features/expenses/expense_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 417 | ExpenseRepositoryImpl Integration Tests recordExpense atomically saves expense, deducts from money account, and creates audit log | نجح |
| 418 | ExpenseRepositoryImpl Integration Tests rejects an account from another branch and rolls back the expense | نجح |
| 419 | ExpenseRepositoryImpl Integration Tests getTotalExpenses correctly computes total sum of expenses | نجح |
| 420 | ExpenseRepositoryImpl Integration Tests deleteExpense refunds the deducted amount back to money account | نجح |

## [features/expenses/expenses_domain_test.dart](../../test/features/expenses/expenses_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 421 | Expense Domain Models Tests ExpenseCategory standard categories exist and findById returns correct category | نجح |
| 422 | Expense Domain Models Tests Expense model holds zero-float Money amount and supports copyWith | نجح |

## [features/expenses/expenses_screen_test.dart](../../test/features/expenses/expenses_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 423 | Receipt, Disbursement & Expense Screens Widget Tests ReceiptVoucherScreen renders form elements in Arabic RTL | نجح |
| 424 | Receipt, Disbursement & Expense Screens Widget Tests DisbursementVoucherScreen renders form elements in Arabic RTL | نجح |
| 425 | Receipt, Disbursement & Expense Screens Widget Tests ExpenseFormScreen renders category chips and amount field | نجح |
| 426 | Receipt, Disbursement & Expense Screens Widget Tests cashier confirms an above-limit expense using the manager PIN | نجح |

## [features/inventory/inventory_cubit_test.dart](../../test/features/inventory/inventory_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 427 | InventoryCubit Unit Tests initial state is InventoryInitial | نجح |
| 428 | InventoryCubit Unit Tests loadInventory loads stock levels and movements | نجح |
| 429 | InventoryCubit Unit Tests adjustStock adjusts quantity and refreshes state | نجح |

## [features/inventory/inventory_domain_test.dart](../../test/features/inventory/inventory_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 430 | StockMovement Domain Model & Types StockMovementType defines correct Arabic names and direction properties | نجح |
| 431 | StockMovement Domain Model & Types StockMovement creates valid transaction entry with Quantity and Money | نجح |
| 432 | StockLevel Domain Model StockLevel computes total inventory valuation deterministically without floats | نجح |
| 433 | StockLevel Domain Model StockLevel computes valuation for fractional quantities (e.g. fabric in meters) | نجح |

## [features/inventory/inventory_repository_test.dart](../../test/features/inventory/inventory_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 434 | InventoryRepositoryImpl Integration Tests normalizes legacy levels and count to canonical unit scale | نجح |
| 435 | InventoryRepositoryImpl Integration Tests displays a legacy fractional piece without rounding it | نجح |
| 436 | InventoryRepositoryImpl Integration Tests damage cannot reduce stock below zero | نجح |
| 437 | InventoryRepositoryImpl Integration Tests records opening stock and computes initial stock levels correctly | نجح |
| 438 | InventoryRepositoryImpl Integration Tests updates stock level with Moving Weighted Average cost upon purchase | نجح |
| 439 | InventoryRepositoryImpl Integration Tests adjustStock calculates delta, records movement, updates stock, and writes audit log | نجح |
| 440 | InventoryRepositoryImpl Integration Tests recordDamage decrements stock and writes audit log | نجح |

## [features/inventory/inventory_screen_test.dart](../../test/features/inventory/inventory_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 441 | Inventory Screen Widget Tests renders inventory overview cards, balances tab and movement ledger | نجح |

## [features/inventory/stock_count_repository_test.dart](../../test/features/inventory/stock_count_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 442 | blocks stock writes only for selected branch positions until cancelled | نجح |
| 443 | a signed-in reviewer posts one valued adjustment and releases the freeze | نجح |
| 444 | operational count queues one bundle for the count and its adjustments | نجح |
| 445 | an unchanged count can post after its base unit is migrated | نجح |
| 446 | stale snapshot stops posting without releasing its freezes | نجح |
| 447 | viewer cannot open a stock count | نجح |
| 448 | a restored count preserves the freeze and still validates its snapshot | نجح |
| 449 | an adjustment failure rolls back earlier adjustments and lock release | نجح |

## [features/inventory/stock_count_screen_test.dart](../../test/features/inventory/stock_count_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 450 | blind count hides balance until submission, then reviews and posts difference | نجح |
| 451 | shows an explicit message when the difference exceeds the supported range | نجح |

## [features/owner/decision_inbox_view_test.dart](../../test/features/owner/decision_inbox_view_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 452 | OwnerPinConfirmDialog Widget Tests entering 4 digits returns PIN | نجح |
| 453 | OwnerPinConfirmDialog Widget Tests canceling dialog returns null | نجح |
| 454 | DecisionInboxView Widget Tests renders pending decisions with sensitive badges and categories | نجح |
| 455 | DecisionInboxView Widget Tests routine item approval triggers fast 1-tap approve without PIN dialog | نجح |
| 456 | DecisionInboxView Widget Tests sensitive item approval opens PIN dialog and verifies PIN before approving | نجح |
| 457 | DecisionInboxView Widget Tests rejection opens reason dialog and rejects decision with reason | نجح |
| 458 | DecisionInboxView Widget Tests switching to resolved tab displays history items | نجح |
| 459 | DecisionInboxView Widget Tests renders empty state when no pending decisions exist | نجح |
| 460 | DecisionInboxView Widget Tests renders consumed, expired, cancelled, and emergency override badges in history | نجح |

## [features/owner/owner_cloud_contract_test.dart](../../test/features/owner/owner_cloud_contract_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 461 | server decision application an acknowledged decision resolves a pending row exactly once | نجح |
| 462 | server decision application a decision update for another tenant or a resolved row is ignored | نجح |
| 463 | server decision application an unsupported decision payload fails the session loudly | نجح |
| 464 | server decision application a local owner decision is never auto-posted by the decision flow | نجح |
| 465 | server decision application create and consume enforce binding, expiry, one-time use, and reviewer metadata | نجح |
| 466 | writer retirement and device replacement a revoked writer keeps committed events and loses write access | نجح |
| 467 | writer retirement and device replacement the owner shell labels unacknowledged data as local-only | نجح |

## [features/owner/owner_cubits_test.dart](../../test/features/owner/owner_cubits_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 468 | OwnerPulseCubit Tests a late result from the previous branch cannot replace the current view | نجح |
| 469 | OwnerPulseCubit Tests initial state has default values | نجح |
| 470 | OwnerPulseCubit Tests loadMetrics fetches metrics and transitions to loaded | نجح |
| 471 | OwnerPulseCubit Tests selectBranch updates selected branch and reloads | نجح |
| 472 | DecisionInboxCubit Tests loadDecisions fetches pending and resolved decisions | نجح |
| 473 | DecisionInboxCubit Tests approveDecision succeeds for routine request without PIN | نجح |
| 474 | DecisionInboxCubit Tests approveDecision succeeds for sensitive request with valid PIN | نجح |
| 475 | DecisionInboxCubit Tests approveDecision fails for sensitive request with invalid PIN | نجح |
| 476 | DecisionInboxCubit Tests rejectDecision updates status and removes from pending | نجح |

## [features/owner/owner_domain_test.dart](../../test/features/owner/owner_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 477 | Owner Domain Models Tests DataFreshness formats labels correctly for live, relative time, and offline | نجح |
| 478 | Owner Domain Models Tests BranchPulseSummary holds per-branch operational snapshot | نجح |
| 479 | Owner Domain Models Tests OwnerPulseMetrics aggregates overall merchant pulse | نجح |
| 480 | Owner Domain Models Tests DecisionItem detects sensitivity rules correctly | نجح |

## [features/owner/owner_pulse_view_test.dart](../../test/features/owner/owner_pulse_view_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 481 | DataFreshnessBadge Widget Tests renders "محدث الآن" when freshness is live | نجح |
| 482 | DataFreshnessBadge Widget Tests renders offline text when offline | نجح |
| 483 | DataFreshnessBadge Widget Tests triggers onRefresh callback when refresh icon is tapped | نجح |
| 484 | DataFreshnessBadge Widget Tests shows loading spinner when isRefreshing is true | نجح |
| 485 | OwnerPulseView Widget Tests renders loading state when initial or loading without data | نجح |
| 486 | OwnerPulseView Widget Tests renders hero sales card and merchant metrics cards in Arabic | نجح |
| 487 | OwnerPulseView Widget Tests shows warning banner when any branch is stale or incomplete | نجح |
| 488 | OwnerPulseView Widget Tests renders "محتاج انتباهك" alert banner when pending approvals exist | نجح |
| 489 | OwnerPulseView Widget Tests allows switching branch via branch filter chips | نجح |
| 490 | local data shows unknown branch connectivity | نجح |
| 491 | OwnerBranchesView Widget Tests renders branch list with status, sales, and shift info | نجح |

## [features/owner/owner_repository_test.dart](../../test/features/owner/owner_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 492 | OwnerRemoteRepositoryImpl Tests competing decisions preserve the first outcome and enqueue once | نجح |
| 493 | OwnerRemoteRepositoryImpl Tests an owner cannot decide for another branch or merchant | نجح |
| 494 | OwnerRemoteRepositoryImpl Tests a locked or deactivated owner cannot record a decision | نجح |
| 495 | OwnerRemoteRepositoryImpl Tests a sensitive persisted request cannot be approved without a PIN | نجح |
| 496 | OwnerRemoteRepositoryImpl Tests pulse only reports confirmed collections and reacts to expense and shift changes | نجح |
| 497 | OwnerRemoteRepositoryImpl Tests getPulseMetrics returns aggregated multi-branch metrics and branch summaries | نجح |
| 498 | OwnerRemoteRepositoryImpl Tests getPulseMetrics filters by branchId when specified | نجح |
| 499 | OwnerRemoteRepositoryImpl Tests getPendingDecisions loads pending items and maps sensitivity | نجح |
| 500 | OwnerRemoteRepositoryImpl Tests approveDecision atomically updates request, creates audit, and enqueues sync event | نجح |
| 501 | OwnerRemoteRepositoryImpl Tests rejectDecision atomically updates request to rejected and enqueues sync event | نجح |
| 502 | OwnerRemoteRepositoryImpl Tests a sensitive request records the authenticated owner after PIN confirmation | نجح |
| 503 | OwnerRemoteRepositoryImpl Tests remote-only branches without totals never inherit local balances | نجح |
| 504 | OwnerRemoteRepositoryImpl Tests pulse computes real expected drawer cash excluding pending cheques and merges server freshness | نجح |

## [features/owner/owner_shell_test.dart](../../test/features/owner/owner_shell_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 505 | AppModeSwitcher Widget Tests renders "وضع المالك" in POS mode and triggers toggle on tap | نجح |
| 506 | AppModeSwitcher Widget Tests renders "نقطة البيع (الكاشير)" in Owner mode | نجح |
| 507 | OwnerShellScreen Widget Tests renders mobile shell with BottomNavigationBar and switches tabs | نجح |
| 508 | OwnerShellScreen Widget Tests renders desktop shell with NavigationRail on wide screen | نجح |

## [features/parties/cheque_voucher_cubit_test.dart](../../test/features/parties/cheque_voucher_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 509 | receipt cheque requires a bank account and cheque number | نجح |
| 510 | disbursement cheque requires a bank account and cheque number | نجح |

## [features/parties/financial_posting_test.dart](../../test/features/parties/financial_posting_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 511 | one 250 receipt settles two invoices and retains the 30 advance | نجح |
| 512 | a receipt entered as a cheque has no financial effect before clearing | نجح |
| 513 | a cheque clears and reverses once and releases only live allocations | نجح |
| 514 | a pending cheque is scoped and can be cancelled without financial effects | نجح |
| 515 | supplier cheque reverses the outgoing bank amount and restores its payable | نجح |
| 516 | oldest invoice is settled before the newer outstanding invoice | نجح |
| 517 | reversing a cheque cleared before scheduling restores the invoice balance | نجح |
| 518 | a cheque reversed before scheduling cannot justify an incomplete schedule | نجح |
| 519 | manual partial installment keeps its original due date and assigns just 30 | نجح |
| 520 | calendar installments keep the selected date in the branch timezone | نجح |
| 521 | debt aging uses the unpaid installment due date | نجح |
| 522 | foreign branch, party, and currency selections roll back the complete voucher | نجح |
| 523 | older unlinked vouchers do not cause inferred assignments to invoices | نجح |
| 524 | a later voucher allocation prevents invoice cancellation | نجح |
| 525 | a balance return releases only excess allocation from its voucher | نجح |
| 526 | debt aging excludes invoice credits with no installment assignment | نجح |
| 527 | supplier voucher respects the purchase due date rather than creation order | نجح |

## [features/parties/parties_cubit_test.dart](../../test/features/parties/parties_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 528 | PartiesCubit Unit Tests initial state is PartiesInitial | نجح |
| 529 | PartiesCubit Unit Tests loadParties seeds defaults and emits PartiesLoaded with customers, accounts and metrics | نجح |
| 530 | PartiesCubit Unit Tests switchTab changes active tab index in state | نجح |
| 531 | PartiesCubit Unit Tests saveCustomer saves customer and updates state | نجح |
| 532 | PartiesCubit Unit Tests saveSupplier saves supplier and updates state | نجح |
| 533 | PartiesCubit Unit Tests recordTransaction updates balance and refreshes ledger | نجح |

## [features/parties/parties_domain_test.dart](../../test/features/parties/parties_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 534 | Customer Domain Model Unit Tests creates customer with zero balance by default and computes debt state accurately | نجح |
| 535 | Customer Domain Model Unit Tests detects debtor, creditor, and credit limit breach states | نجح |
| 536 | Supplier Domain Model Unit Tests computes payables, advance credit, and settled states | نجح |
| 537 | MoneyAccount Domain Model Unit Tests parses types and provides localized Arabic names | نجح |
| 538 | MoneyAccount Domain Model Unit Tests creates MoneyAccount with zero float Money balances | نجح |
| 539 | PartyTransaction Domain Model Unit Tests defines correct Arabic transaction types and directions | نجح |

## [features/parties/parties_screen_test.dart](../../test/features/parties/parties_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 540 | Parties & Accounts Screen Widget Tests renders parties screen with tabs, metrics and general cash customer | نجح |
| 541 | Parties & Accounts Screen Widget Tests shows a legacy unassigned account without offering it for transfers | نجح |
| 542 | Parties & Accounts Screen Widget Tests can create a new customer and see it in customers list | نجح |
| 543 | Parties & Accounts Screen Widget Tests can open party details commercial memory and see statement of account | نجح |
| 544 | Parties & Accounts Screen Widget Tests can record collection from customer inside party detail screen | نجح |

## [features/parties/party_repository_test.dart](../../test/features/parties/party_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 545 | PartyRepositoryImpl Integration Tests a customer profile cannot be overwritten from another branch | نجح |
| 546 | PartyRepositoryImpl Integration Tests same-phone customers keep separate balances and vouchers by branch | نجح |
| 547 | PartyRepositoryImpl Integration Tests unassigned historical parties remain readable and cannot be edited | نجح |
| 548 | PartyRepositoryImpl Integration Tests rejects a transfer to another branch and preserves both balances | نجح |
| 549 | PartyRepositoryImpl Integration Tests checks that the transfer currency matches the branch accounts | نجح |
| 550 | PartyRepositoryImpl Integration Tests posts two opposite legs and safely retries the same transfer | نجح |
| 551 | PartyRepositoryImpl Integration Tests attributes cash movements only to a matching open shift | نجح |
| 552 | PartyRepositoryImpl Integration Tests account metadata edits keep the posted balance and opening intact | نجح |
| 553 | PartyRepositoryImpl Integration Tests seedDefaultPartiesIfEmpty creates general cash customer and primary cash drawer | نجح |
| 554 | PartyRepositoryImpl Integration Tests saveCustomer with initial debtor balance creates party and opening transaction | نجح |
| 555 | PartyRepositoryImpl Integration Tests saveSupplier with initial payable creates supplier and opening transaction | نجح |
| 556 | PartyRepositoryImpl Integration Tests recordPartyTransaction customer collection reduces debt and increases cash drawer | نجح |
| 557 | PartyRepositoryImpl Integration Tests recordPartyTransaction supplier settlement reduces payable and decreases cash drawer | نجح |
| 558 | PartyRepositoryImpl Integration Tests computes total receivables and total payables accurately without floats | نجح |

## [features/parties/payment_allocation_dialog_test.dart](../../test/features/parties/payment_allocation_dialog_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 559 | payment defaults to automatic allocation | نجح |

## [features/products/product_domain_test.dart](../../test/features/products/product_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 560 | Unit & Category Domain Models Unit entity distinguishes discrete vs fractional scale | نجح |
| 561 | Unit & Category Domain Models Category entity supports Arabic name and equality | نجح |
| 562 | Product & Packaging Units Domain Models ProductPackagingUnit converts package quantity to base quantity accurately | نجح |
| 563 | Product & Packaging Units Domain Models Product creates valid aggregate with base unit, Money prices and packaging units | نجح |
| 564 | PresetCatalogSeeder Service seeds Garment Supplies beachhead units and categories with zero float precision | نجح |
| 565 | PresetCatalogSeeder Service seeds Supermarket units and categories | نجح |

## [features/products/product_repository_test.dart](../../test/features/products/product_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 566 | ProductRepositoryImpl Integration Tests an existing product cannot be reassigned to another branch | نجح |
| 567 | ProductRepositoryImpl Integration Tests each branch resolves its own base and packaging barcodes | نجح |
| 568 | ProductRepositoryImpl Integration Tests opening stock uses canonical scale and cannot be applied twice | نجح |
| 569 | ProductRepositoryImpl Integration Tests base unit cannot change after a posted movement | نجح |
| 570 | ProductRepositoryImpl Integration Tests seedDefaultsIfEmpty seeds units and categories for garment supplies | نجح |
| 571 | ProductRepositoryImpl Integration Tests saveProduct creates product with packaging units and opening stock atomically | نجح |

## [features/products/products_cubit_test.dart](../../test/features/products/products_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 572 | ProductsCubit Unit Tests initial state is ProductsInitial | نجح |
| 573 | ProductsCubit Unit Tests loadProducts emits Loading then Loaded with categories and units | نجح |
| 574 | ProductsCubit Unit Tests saveProduct saves product and updates state | نجح |
| 575 | ProductsCubit Unit Tests surfaces a rejected opening stock save to the form | نجح |

## [features/products/products_screen_test.dart](../../test/features/products/products_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 576 | Products Screen Widget Tests shows empty state initially and can open ProductFormScreen | نجح |
| 577 | Products Screen Widget Tests can create a new product and see it in products list | نجح |

## [features/purchases/purchase_form_cubit_test.dart](../../test/features/purchases/purchase_form_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 578 | PurchaseFormCubit Tests init loads products, suppliers, and money accounts | نجح |
| 579 | PurchaseFormCubit Tests addItem, update quantity, update cost, and remove item | نجح |
| 580 | PurchaseFormCubit Tests payment modes calculate effectivePaidAmount and remainingAmount correctly | نجح |
| 581 | PurchaseFormCubit Tests submitPurchase saves cash purchase and updates inventory & drawer | نجح |
| 582 | PurchaseFormCubit Tests submitPurchase saves credit purchase and updates supplier debt | نجح |
| 583 | PurchaseFormCubit Tests submitPurchase validates empty cart and missing supplier | نجح |

## [features/purchases/purchase_repository_test.dart](../../test/features/purchases/purchase_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 584 | PurchaseRepositoryImpl Integration Tests operational receipt posts one numbered bundle and retries safely | نجح |
| 585 | PurchaseRepositoryImpl Integration Tests mixed purchase capitalizes net line cost after discount and tax extraction | نجح |
| 586 | PurchaseRepositoryImpl Integration Tests stores discount shares and unknown allocation for manual header tax | نجح |
| 587 | PurchaseRepositoryImpl Integration Tests rejects a fully paid purchase for a supplier from another branch | نجح |
| 588 | PurchaseRepositoryImpl Integration Tests rejects a payment account from another branch and rolls back the purchase | نجح |
| 589 | PurchaseRepositoryImpl Integration Tests a 50 piastre pack keeps its value through the last sale | نجح |
| 590 | PurchaseRepositoryImpl Integration Tests a fractional receipt derives the cost per physical meter | نجح |
| 591 | PurchaseRepositoryImpl Integration Tests receivePurchase with full cash payment updates stock, MWA, drawer, and audit | نجح |
| 592 | PurchaseRepositoryImpl Integration Tests receivePurchase with credit tracks supplier debt and party transaction | نجح |
| 593 | PurchaseRepositoryImpl Integration Tests receivePurchase handles bulk packaging multiplier | نجح |
| 594 | PurchaseRepositoryImpl Integration Tests retrieves purchases, details, items, and payments | نجح |
| 595 | PurchaseRepositoryImpl Integration Tests generateNextInvoiceNumber generates sequential invoice numbers | نجح |

## [features/purchases/purchases_cubit_test.dart](../../test/features/purchases/purchases_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 596 | PurchasesCubit Tests loadPurchases loads purchases with supplier details | نجح |
| 597 | PurchasesCubit Tests loadPurchaseDetails loads single purchase with items and payments | نجح |

## [features/purchases/purchases_domain_test.dart](../../test/features/purchases/purchases_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 598 | PurchaseInvoice Entity computes isFullyPaid and isCreditPurchase correctly | نجح |
| 599 | PurchaseItem & MWA Cost Calculation calculates totalBaseQuantity with packaging unit multiplier | نجح |
| 600 | PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly when existing stock is 0 | نجح |
| 601 | PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly with existing positive stock | نجح |
| 602 | PurchaseItem & MWA Cost Calculation recalculates MWA cost correctly with packaging multiplier and fractional weights | نجح |
| 603 | PurchaseCart & Line Items adds items and recalculates subtotal and total | نجح |
| 604 | PurchaseCart & Line Items handles discounts and tax correctly | نجح |
| 605 | PurchaseCart & Line Items updates quantity and removes item when set to zero | نجح |
| 606 | PurchasePayment Entity creates payment with standard payment methods | نجح |

## [features/purchases/purchases_screen_test.dart](../../test/features/purchases/purchases_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 607 | Purchases Screen & Flow Widget Tests tap "اشتريت" on Home navigates to /purchases/new and displays form | نجح |
| 608 | Purchases Screen & Flow Widget Tests fills purchase form and submits cash purchase successfully | نجح |
| 609 | Purchases Screen & Flow Widget Tests tap invoice on purchases list opens PurchaseDetailScreen | نجح |

## [features/reports/report_file_export_test.dart](../../test/features/reports/report_file_export_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 610 | CSV export preserves the UTF-8 BOM and quoted values | نجح |
| 611 | PDF export produces a document from Arabic and quoted CSV | نجح |
| 612 | destination receives the exact file name, type and bytes | نجح |

## [features/reports/report_large_period_test.dart](../../test/features/reports/report_large_period_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 613 | a 100,000 invoice period preserves exact totals and branch scope | نجح |

## [features/reports/report_repository_test.dart](../../test/features/reports/report_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 614 | ReportRepositoryImpl Integration Tests the same posting instant belongs to different branch business dates | نجح |
| 615 | ReportRepositoryImpl Integration Tests reports reconcile taxed sales and returns before next midnight | نجح |
| 616 | ReportRepositoryImpl Integration Tests getDailyClosingSummary correctly aggregates sales, cogs, profit, expenses and shift | نجح |
| 617 | ReportRepositoryImpl Integration Tests daily net collections count posted customer money once and exclude transfers | نجح |
| 618 | ReportRepositoryImpl Integration Tests getSalesReport aggregates top products, category breakdown, and staff cashier performance | نجح |
| 619 | ReportRepositoryImpl Integration Tests getInventoryValuationReport computes stock capital cost and potential retail value | نجح |
| 620 | ReportRepositoryImpl Integration Tests branch reports exclude another catalog while retaining historical inventory value | نجح |
| 621 | ReportRepositoryImpl Integration Tests getDebtsAgingReport extracts customer debts and supplier payables | نجح |
| 622 | ReportRepositoryImpl Integration Tests debts and advances stay separate within a branch even for inactive parties | نجح |
| 623 | ReportRepositoryImpl Integration Tests getProfitLossReport computes P&L accurately | نجح |
| 624 | ReportRepositoryImpl Integration Tests CsvExportService generates valid RFC-4180 CSV with UTF-8 BOM | نجح |

## [features/reports/reports_cubit_test.dart](../../test/features/reports/reports_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 625 | ReportsCubit Unit Tests initial state has default tab dailyClosing and today date filter | نجح |
| 626 | ReportsCubit Unit Tests selectTab transitions active tab and clears export | نجح |
| 627 | ReportsCubit Unit Tests loadReportData fetches daily closing summary when active tab is dailyClosing | نجح |
| 628 | ReportsCubit Unit Tests changeDateFilter updates date range and reloads report data | نجح |
| 629 | ReportsCubit Unit Tests exportCurrentReportToCsv generates CSV and sets exportedCsv | نجح |
| 630 | ReportsCubit Unit Tests profit tab exports the loaded profit and loss figures | نجح |

## [features/reports/reports_domain_test.dart](../../test/features/reports/reports_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 631 | Reports Domain Models Unit Tests ReportDateRange calculates accurate bounds across presets | نجح |
| 632 | Reports Domain Models Unit Tests custom dates include the whole final calendar day | نجح |
| 633 | Reports Domain Models Unit Tests branch calendar boundaries follow daylight saving and a shared instant | نجح |
| 634 | Reports Domain Models Unit Tests ProfitLossReport.calculate computes gross and net profit without floating point errors | نجح |
| 635 | Reports Domain Models Unit Tests LowStockAlertItem identifies out of stock and low stock thresholds | نجح |
| 636 | Reports Domain Models Unit Tests DailyClosingSummary.empty initializes zeroed financial metrics | نجح |

## [features/reports/reports_filters_operations_parity_test.dart](../../test/features/reports/reports_filters_operations_parity_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 637 | combined filters align across all 6 reports and CSV export matches totals | نجح |
| 638 | cashier is denied profit report under strict capability enforcement | نجح |

## [features/reports/reports_screen_test.dart](../../test/features/reports/reports_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 639 | ReportsDashboardScreen renders tabs, filters and default daily closing view | نجح |
| 640 | Switching tabs displays respective report views | نجح |
| 641 | Export CSV sends a file to the destination and confirms saving | نجح |

## [features/returns/invoice_notes_section_test.dart](../../test/features/returns/invoice_notes_section_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 642 | requires a reason and shows the saved note and history | نجح |
| 643 | cashier can see the note without a correction button | نجح |

## [features/returns/return_repository_test.dart](../../test/features/returns/return_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 644 | ReturnRepositoryImpl Integration Tests linked sale returns reject overcredits and refund exact net and tax across partial returns | نجح |
| 645 | ReturnRepositoryImpl Integration Tests linked purchase returns track their source and reject quantities beyond it | نجح |
| 646 | ReturnRepositoryImpl Integration Tests does not guess tax for a linked invoice with an unallocated header tax | نجح |
| 647 | ReturnRepositoryImpl Integration Tests a linked return cannot alter an invoice from another branch | نجح |
| 648 | ReturnRepositoryImpl Integration Tests sale cancellation reverses the signed historical carrying value | نجح |
| 649 | ReturnRepositoryImpl Integration Tests partial damaged return consumes its allocation and final return gets residual | نجح |
| 650 | ReturnRepositoryImpl Integration Tests cancellation leaves an invoice with a linked return intact | نجح |
| 651 | ReturnRepositoryImpl Integration Tests untracked returns do not create stock or movements | نجح |
| 652 | ReturnRepositoryImpl Integration Tests mixed scale sale return restores physical base quantity | نجح |
| 653 | ReturnRepositoryImpl Integration Tests purchase return exceeding stock rolls back | نجح |
| 654 | ReturnRepositoryImpl Integration Tests cancelling an untracked sale does not change stock | نجح |
| 655 | ReturnRepositoryImpl Integration Tests purchase cancellation reverses historic untracked movement using its scale | نجح |
| 656 | ReturnRepositoryImpl Integration Tests processSaleReturn with resaleable item restores stock and refunds cash | نجح |
| 657 | ReturnRepositoryImpl Integration Tests processSaleReturn with damaged item does NOT increase salable stock | نجح |
| 658 | ReturnRepositoryImpl Integration Tests processPurchaseReturn deducts stock and decreases supplier payable debt | نجح |
| 659 | ReturnRepositoryImpl Integration Tests cancelSaleInvoice sets status to cancelled and reverses inventory and payments | نجح |
| 660 | ReturnRepositoryImpl Integration Tests a cheaper replacement pays the walk-in the net difference once | نجح |
| 661 | ReturnRepositoryImpl Integration Tests a walk-in exchange links both documents and accepts the net cash difference | نجح |

## [features/returns/returns_cubit_test.dart](../../test/features/returns/returns_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 662 | ReturnCubit Unit Tests loadForSale loads sale items and updates quantities | نجح |
| 663 | ExchangeCubit Unit Tests adds returned and replacement items, submits exchange successfully | نجح |
| 664 | ReturnsListCubit Unit Tests loadReturns populates list of return records | نجح |

## [features/returns/returns_domain_test.dart](../../test/features/returns/returns_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 665 | Returns Domain Models Unit Tests copy retains source sale line | نجح |
| 666 | Returns Domain Models Unit Tests ReturnItemRecord correctly calculates baseQuantity with multiplier | نجح |
| 667 | Returns Domain Models Unit Tests ReturnRecord stores financial and audit fields with zero-float precision | نجح |
| 668 | Returns Domain Models Unit Tests ExchangeCart calculates delta when replacement costs more (customer pays) | نجح |
| 669 | Returns Domain Models Unit Tests ExchangeCart calculates delta when replacement costs less (store refunds) | نجح |
| 670 | Returns Domain Models Unit Tests ExchangeCart detects even swap with zero variance | نجح |
| 671 | Returns Domain Models Unit Tests ReturnEnums correctly serialize and parse Arabic labels | نجح |

## [features/returns/returns_screen_test.dart](../../test/features/returns/returns_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 672 | Returns Presentation Screens Tests ReturnsListScreen renders header, filters and empty state | نجح |
| 673 | Returns Presentation Screens Tests ReturnFormScreen renders loaded sale items and refund options | نجح |
| 674 | Returns Presentation Screens Tests ExchangeScreen renders returned items and exchange sections | نجح |
| 675 | Returns Presentation Screens Tests SaleDetailScreen displays Return, Exchange, and Void action buttons | نجح |
| 676 | Returns Presentation Screens Tests owner previews and confirms a lower price from the invoice | نجح |

## [features/sales/pos_commercial_memory_and_documents_test.dart](../../test/features/sales/pos_commercial_memory_and_documents_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 677 | last customer unit price is hinted without silent override and applied explicitly | نجح |
| 678 | camera barcode permission denied falls back gracefully while manual scan works | نجح |
| 679 | checkoutSale rejects PaymentMethod.cheque directly and pending cheque does not inflate cash or bank | نجح |
| 680 | BusinessDocumentService produces real A4/80mm PDFs, non-PII QR, ESC/POS, disconnected status, and read-only reprints | نجح |

## [features/sales/pos_cubit_test.dart](../../test/features/sales/pos_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 681 | PosCubit Unit & Workflow Tests pages catalog and scans products beyond the first page | نجح |
| 682 | PosCubit Unit & Workflow Tests keeps the latest search when an earlier request finishes late | نجح |
| 683 | PosCubit Unit & Workflow Tests search does not cancel an in-progress scan | نجح |
| 684 | PosCubit Unit & Workflow Tests treats search wildcards literally and rejects ambiguous scans | نجح |
| 685 | PosCubit Unit & Workflow Tests filters categories and stays within the selected branch | نجح |
| 686 | PosCubit Unit & Workflow Tests initializes and resets to the branch walk-in customer | نجح |
| 687 | PosCubit Unit & Workflow Tests init loads catalog, customers, and default cash drawer | نجح |
| 688 | PosCubit Unit & Workflow Tests cart operations: add, increment, discount, remove, clear | نجح |
| 689 | PosCubit Unit & Workflow Tests scanBarcode adds item instantly by barcode | نجح |
| 690 | PosCubit Unit & Workflow Tests scans the local packaging barcode with its price and conversion | نجح |
| 691 | PosCubit Unit & Workflow Tests checkoutCash completes sale, calculates change, and updates drawer | نجح |
| 692 | PosCubit Unit & Workflow Tests checkoutCredit blocks general cash customer and succeeds for registered customer | نجح |
| 693 | PosCubit Unit & Workflow Tests checkoutSplit handles multi-payment (Cash + InstaPay) | نجح |

## [features/sales/pos_screen_test.dart](../../test/features/sales/pos_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 694 | POS Screen & Checkout Dialog Widget Tests navigate to POS, add product to cart, and checkout with cash | نجح |
| 695 | POS Screen & Checkout Dialog Widget Tests a cashier discount prompts for a manager PIN before posting | نجح |
| 696 | POS Screen & Checkout Dialog Widget Tests locking closes checkout and requires a new cart after sign-in | نجح |
| 697 | POS Screen & Checkout Dialog Widget Tests Sales list screen displays sales invoices and navigates to details | نجح |

## [features/sales/sale_repository_test.dart](../../test/features/sales/sale_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 698 | SaleRepositoryImpl Integration Tests posts mixed tax snapshots and quotes only posted net and tax for a return | نجح |
| 699 | SaleRepositoryImpl Integration Tests stores exact invoice discount shares and zero line tax at checkout | نجح |
| 700 | SaleRepositoryImpl Integration Tests rejects a fully paid sale for a customer from another branch | نجح |
| 701 | SaleRepositoryImpl Integration Tests requires actual payment for a walk-in sale even if its header claims paid | نجح |
| 702 | SaleRepositoryImpl Integration Tests rejects a payment account from another branch and rolls back the sale | نجح |
| 703 | SaleRepositoryImpl Integration Tests generateNextInvoiceNumber generates sequential padded invoice numbers | نجح |
| 704 | SaleRepositoryImpl Integration Tests checkoutSale deducts one whole meter from fractional stock, cash and audit | نجح |
| 705 | SaleRepositoryImpl Integration Tests overselling tracked stock leaves the invoice and stock untouched | نجح |
| 706 | SaleRepositoryImpl Integration Tests checkoutSale atomic execution: Partial Payment & Credit (آجل) updates customer debt | نجح |
| 707 | SaleRepositoryImpl Integration Tests checkoutSale atomic execution: Split Multi-Payment (Cash + InstaPay) | نجح |
| 708 | SaleRepositoryImpl Integration Tests getSales supports search query and customer filtering | نجح |

## [features/sales/sales_cubit_test.dart](../../test/features/sales/sales_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 709 | SalesCubit Unit Tests loadSales loads invoices list with customer names | نجح |
| 710 | SalesCubit Unit Tests search filters invoices by invoice number or customer name | نجح |
| 711 | SalesCubit Unit Tests loadSaleDetails retrieves invoice, items and payments | نجح |

## [features/sales/sales_domain_test.dart](../../test/features/sales/sales_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 712 | Sales Domain Models & Cart Engine Unit Tests Cart starts empty with general cash customer | نجح |
| 713 | Sales Domain Models & Cart Engine Unit Tests Cart correctly computes subtotal for discrete products | نجح |
| 714 | Sales Domain Models & Cart Engine Unit Tests Cart correctly computes subtotal for fractional products without floats | نجح |
| 715 | Sales Domain Models & Cart Engine Unit Tests Adding same product with same unit increments quantity | نجح |
| 716 | Sales Domain Models & Cart Engine Unit Tests Cart supports packaging units multiplier (e.g. Box of 12) | نجح |
| 717 | Sales Domain Models & Cart Engine Unit Tests Cart applies line discounts and invoice discount accurately | نجح |
| 718 | Sales Domain Models & Cart Engine Unit Tests SaleInvoice evaluates payment status and credit debt accurately | نجح |
| 719 | Sales Domain Models & Cart Engine Unit Tests SalePayment and PaymentMethod provide localized Arabic names | نجح |

## [features/settings/settings_and_tax_test.dart](../../test/features/settings/settings_and_tax_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 720 | owner saves settings with audit log and cashier is denied | نجح |
| 721 | currency change allowed before posting and blocked after first sale | نجح |
| 722 | exclusive and inclusive tax defaults apply to new drafts and exempt product stays exempt | نجح |
| 723 | changing tax settings after sale does not affect posted sale or partial return snapshot | نجح |

## [features/shifts/shift_cubit_test.dart](../../test/features/shifts/shift_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 724 | ShiftCubit Tests loadActiveShift correctly detects no active shift, opens shift, and closes shift | نجح |

## [features/shifts/shift_repository_test.dart](../../test/features/shifts/shift_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 725 | ShiftRepositoryImpl & Money Transfers Tests can open a shift, prevents opening duplicate active shifts | نجح |
| 726 | ShiftRepositoryImpl & Money Transfers Tests pending reconciliation remains the active shift and blocks handoff | نجح |
| 727 | ShiftRepositoryImpl & Money Transfers Tests calculateShiftSummary aggregates cash sales, collections, disbursements, expenses and transfers | نجح |
| 728 | ShiftRepositoryImpl & Money Transfers Tests partyRepo.transferMoney atomically transfers funds between accounts | نجح |

## [features/shifts/shifts_domain_test.dart](../../test/features/shifts/shifts_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 729 | CashShift & ShiftSummary Domain Tests CashShift correctly reflects open/closed status and deficit/surplus/balanced | نجح |
| 730 | CashShift & ShiftSummary Domain Tests ShiftSummary correctly calculates expected cash with zero floating-point error | نجح |

## [features/shifts/shifts_screen_test.dart](../../test/features/shifts/shifts_screen_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 731 | CashShiftScreen Widget Tests CashShiftScreen displays open shift form when no active shift exists | نجح |

## [features/sync/control_plane_client_test.dart](../../test/features/sync/control_plane_client_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 732 | PiiSanitizer strips phone numbers, emails, PINs, bearer tokens, and forbidden keys | نجح |
| 733 | ServerCloudSyncClient fetches messages/flags and sends sanitized errors and deduplicated telemetry | نجح |
| 734 | OperatorControlCache persists feature flags and filters expired messages offline | نجح |

## [features/sync/legacy_event_transport_test.dart](../../test/features/sync/legacy_event_transport_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 735 | legacy party insertion carries the immutable opening transaction | نجح |
| 736 | every outbox type has one declared bundle action | نجح |
| 737 | a carried row keeps its identity and verifies like a gateway bundle | نجح |
| 738 | a disconnected queue is migrated once and delivered exactly once after a lost acknowledgement | نجح |
| 739 | rows queued in the same second as a bundle are delivered after it | نجح |
| 740 | rows the bundle-only server had already rejected are migrated and delivered | نجح |
| 741 | a non-bundle server keeps receiving legacy rows unchanged | نجح |
| 742 | a retired writer carries its queued rows through recovery intake | نجح |
| 743 | an unresolved device leaves the queue untouched and reports why | نجح |

## [features/sync/operator_control_service_test.dart](../../test/features/sync/operator_control_service_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 744 | a refresh stores the branch messages and flags | نجح |
| 745 | messages and flags keep working without a network | نجح |
| 746 | a message expires and a dismissed one stays hidden | نجح |
| 747 | a failing read never throws out of refresh | نجح |
| 748 | error reports are scrubbed, queued offline and sent once | نجح |
| 749 | an undeliverable report is retried in order, a refused one is dropped | نجح |
| 750 | a flood of distinct failures is capped | نجح |
| 751 | only canonical, scrubbed telemetry leaves the device | نجح |
| 752 | telemetry queued offline is sent by the next session | نجح |
| 753 | a queue holding a non-canonical event never sends it | نجح |
| 754 | flags silence the channels without discarding what is queued | نجح |
| 755 | posted actions map to milestones and nothing else | نجح |
| 756 | a sync session that reaches the server refreshes the control plane | نجح |

## [features/sync/operator_messages_banner_test.dart](../../test/features/sync/operator_messages_banner_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 757 | shows the live messages and hides a dismissed one | نجح |
| 758 | a message leaves at its expiry without a new sync | نجح |
| 759 | a message that arrives after the first load shows up | نجح |
| 760 | the operator_messages flag switches the banner off | نجح |
| 761 | nothing is drawn while the control plane is not registered | نجح |
| 762 | long Arabic messages fit a narrow right-to-left screen | نجح |

## [features/sync/posting_bundle_roundtrip_test.dart](../../test/features/sync/posting_bundle_roundtrip_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 763 | a real gateway sale is pushed once and pulling it back never mutates the local ledger | نجح |
| 764 | an interruption before posting keeps the same bundle for reconnect | نجح |
| 765 | a lost acknowledgement keeps the same bundle identity for retry | نجح |
| 766 | unsupported versions fail permanently while gaps stay retryable | نجح |
| 767 | an out-of-order posting page advances only the posting cursor | نجح |

## [features/sync/server_cloud_sync_client_test.dart](../../test/features/sync/server_cloud_sync_client_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 768 | ServerCloudSyncClient checkConnection reaches the health endpoint | نجح |
| 769 | ServerCloudSyncClient pushEvents returns one outcome per submitted event | نجح |
| 770 | ServerCloudSyncClient a missing or partial acknowledgement is an ambiguous failure | نجح |
| 771 | ServerCloudSyncClient posting bundles require authenticated transport and matching hash | نجح |
| 772 | ServerCloudSyncClient pushEvents splits large batches and acknowledges each | نجح |
| 773 | ServerCloudSyncClient pullDelta resumes from the after cursor and follows pages | نجح |
| 774 | ServerCloudSyncClient posting pulls request the posting scope explicitly | نجح |
| 775 | ServerCloudSyncClient a delta from the wrong scope is rejected | نجح |
| 776 | ServerCloudSyncClient server rejection codes are preserved for permanent failure | نجح |
| 777 | ServerCloudSyncClient a posting pull follows more than 200 events across pages | نجح |
| 778 | ServerCloudSyncClient a delta response without updates is rejected | نجح |
| 779 | ServerCloudSyncClient a server stuck on the same cursor does not loop forever | نجح |
| 780 | ServerCloudSyncClient device status is fetched only after an authenticated capability probe | نجح |
| 781 | ServerCloudSyncClient device status without bearer or capability returns null | نجح |
| 782 | ServerCloudSyncClient licence refresh returns token, device token and server time | نجح |
| 783 | ServerCloudSyncClient recovery intake requires capability, bearer, matching ack and hash | نجح |
| 784 | ServerCloudSyncClient pullDeltaPage requests one scoped page and parses its cursor | نجح |
| 785 | ServerCloudSyncClient fetchBranchWatermark requires restore_reconcile_v1 capability | نجح |

## [features/sync/sync_cubit_lifecycle_test.dart](../../test/features/sync/sync_cubit_lifecycle_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 786 | newer connectivity stream update wins over initial check | نجح |
| 787 | partial push is an error and does not record successful sync | نجح |
| 788 | retry reserves the sync operation while failed events reset | نجح |
| 789 | closing during pending count lookup does not emit afterward | نجح |

## [features/sync/sync_cubit_test.dart](../../test/features/sync/sync_cubit_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 790 | SyncCubit Unit Tests initial state has default values | نجح |
| 791 | SyncCubit Unit Tests updates isOnline when connectivity changes | نجح |
| 792 | SyncCubit Unit Tests updates pendingCount as outbox events are enqueued | نجح |
| 793 | SyncCubit Unit Tests sync() emits syncing then success on successful sync | نجح |
| 794 | SyncCubit Unit Tests sync() emits error when offline | نجح |
| 795 | SyncCubit Unit Tests retryFailed() resets failed events and runs sync | نجح |

## [features/sync/sync_domain_test.dart](../../test/features/sync/sync_domain_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 796 | Sync Domain Models Unit Tests SyncEvent correctly serializes to and from JSON | نجح |
| 797 | Sync Domain Models Unit Tests SyncEvent fromEntry correctly parses SyncOutboxEntry | نجح |
| 798 | Sync Domain Models Unit Tests SyncPushResult and SyncSessionResult evaluate success metrics correctly | نجح |
| 799 | Sync Domain Models Unit Tests SyncRemoteUpdate parses remote delta update | نجح |

## [features/sync/sync_outbox_integration_test.dart](../../test/features/sync/sync_outbox_integration_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 800 | Atomic Outbox Integration Tests checkoutSale enqueues a sale event into sync_outbox | نجح |
| 801 | Atomic Outbox Integration Tests saveCustomer enqueues customer events for insert and update | نجح |
| 802 | Atomic Outbox Integration Tests saveSupplier enqueues supplier events for insert and update | نجح |
| 803 | Atomic Outbox Integration Tests recordExpense enqueues expense event into sync_outbox | نجح |
| 804 | Atomic Outbox Integration Tests recordMovement enqueues stock_movement event into sync_outbox | نجح |

## [features/sync/sync_repository_test.dart](../../test/features/sync/sync_repository_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 805 | SyncRepositoryImpl Tests app configuration leaves the outbox intact without a cloud service | نجح |
| 806 | SyncRepositoryImpl Tests sync refreshes the licence and stores fresh credentials | نجح |
| 807 | SyncRepositoryImpl Tests a failed licence refresh still delivers the committed outbox | نجح |
| 808 | SyncRepositoryImpl Tests a licence refresh rejects unsigned, wrong-device and owner licences while keeping the outbox flowing | نجح |
| 809 | SyncRepositoryImpl Tests a higher writer epoch from the same writer is accepted | نجح |
| 810 | SyncRepositoryImpl Tests a branch session only sends events belonging to that branch | نجح |
| 811 | SyncRepositoryImpl Tests an omitted acknowledgement preserves the event for retry | نجح |
| 812 | SyncRepositoryImpl Tests acknowledgements for a different merchant cannot change the outbox | نجح |
| 813 | SyncRepositoryImpl Tests an overlapping call does not resend an in-flight event | نجح |
| 814 | SyncRepositoryImpl Tests a lost response leaves the event eligible with its original identity | نجح |
| 815 | SyncRepositoryImpl Tests a failed pull batch rolls back earlier updates and reports failure | نجح |
| 816 | SyncRepositoryImpl Tests branch sync does not apply revocations outside its tenant or branch | نجح |
| 817 | SyncRepositoryImpl Tests a pull in one branch does not skip an older update in another | نجح |
| 818 | SyncRepositoryImpl Tests legacy sync keeps posting bundles pending even during forced sync | نجح |
| 819 | SyncRepositoryImpl Tests enqueueEvent successfully inserts pending event into outbox | نجح |
| 820 | SyncRepositoryImpl Tests watchPendingEventsCount emits updated counts | نجح |
| 821 | SyncRepositoryImpl Tests syncAll returns offline result when disconnected | نجح |
| 822 | SyncRepositoryImpl Tests syncAll pushes pending events and transitions them to synced | نجح |
| 823 | SyncRepositoryImpl Tests syncAll handles partial push failure and updates retryCount | نجح |
| 824 | SyncRepositoryImpl Tests syncAll marks event as failed when retryCount reaches 5 | نجح |
| 825 | SyncRepositoryImpl Tests retryFailedEvents resets failed events to pending with retryCount 0 | نجح |
| 826 | SyncRepositoryImpl Tests syncAll pulls and applies remote delta updates (user deactivation, product upsert, approval) | نجح |
| 827 | a restarted session retries an abandoned event with its original ID | نجح |
| 828 | pull cursor persistence the saved cursor resumes the next pull and persists per scope | نجح |
| 829 | pull cursor persistence control and posting keep independent cursor scopes | نجح |
| 830 | pull cursor persistence a posted sale pulled back does not mutate the ledger or fail | نجح |
| 831 | pull cursor persistence a failed pull application does not advance the cursor | نجح |
| 832 | A3 reconnect ordering and control plane reconnect applies trusted status, staff/policy control, licence, push, then posting pages in that order | نجح |
| 833 | A3 reconnect ordering and control plane a mid-page error keeps earlier committed pages and does not advance the failed page cursor | نجح |
| 834 | A3 reconnect ordering and control plane revoked devices and retired writer epochs deliver through the restricted recovery intake instead of the normal push path | نجح |
| 835 | A3 reconnect ordering and control plane offline events of a disabled employee are retained and labelled certain or uncertain from the trusted sync reference | نجح |

## [features/sync/sync_widget_test.dart](../../test/features/sync/sync_widget_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 836 | SyncStatusBadge & SyncStatusSheet Widget Tests renders "متزامن" when state is healthy synced | نجح |
| 837 | SyncStatusBadge & SyncStatusSheet Widget Tests initial state does not claim a completed sync | نجح |
| 838 | SyncStatusBadge & SyncStatusSheet Widget Tests renders pending count badge when pending events exist | نجح |
| 839 | SyncStatusBadge & SyncStatusSheet Widget Tests renders "مزامنة..." when state is syncing | نجح |
| 840 | SyncStatusBadge & SyncStatusSheet Widget Tests renders "خطأ مزامنة" when state has error | نجح |
| 841 | SyncStatusBadge & SyncStatusSheet Widget Tests closing the owner removes only the sync sheet | نجح |
| 842 | SyncStatusBadge & SyncStatusSheet Widget Tests tapping badge opens SyncStatusSheet bottom sheet | نجح |
| 843 | SyncStatusBadge & SyncStatusSheet Widget Tests pending events from a revoked employee show the owner review mark and their revocation window | نجح |

## [widget_test.dart](../../test/widget_test.dart)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 844 | owner route uses the authenticated merchant and labels local data | نجح |
| 845 | a disabled employee session shows the approved revocation message with Lock Session and Switch User actions | نجح |
| 846 | activated home reuses its sync controller across layouts | نجح |
| 847 | home actions remain reachable at 320.0 with large RTL text | نجح |
| 848 | home actions remain reachable at 800.0 with large RTL text | نجح |
| 849 | home actions remain reachable at 1280.0 with large RTL text | نجح |

## [بوابة الخادم](../../supabase/functions/gateway/contract_test.ts)

| رقم | الحالة | النتيجة |
|---:|---|---|
| 850 | OPTIONS answers the CORS preflight | نجح |
| 851 | unknown routes return 404 | نجح |
| 852 | activation rejects incomplete requests before any RPC | نجح |
| 853 | device routes refuse missing or malformed tokens | نجح |
| 854 | health without a device token advertises no capabilities | نجح |
| 855 | health with a device token advertises scoped pulls | نجح |
| 856 | admin routes refuse anonymous callers | نجح |
| 857 | device tokens round-trip their merchant/branch/device/role/epoch binding | نجح |
| 858 | owner device tokens carry role owner with no writer binding | نجح |
| 859 | writer device tokens require a writer id and positive epoch | نجح |
| 860 | legacy device tokens without a role are treated as writers | نجح |
| 861 | owner device tokens cannot push operational bundles | نجح |
| 862 | a token cannot read a branch outside its claim | نجح |
| 863 | only control and posting pull scopes are accepted | نجح |
| 864 | an event id that disagrees with its payload is refused | نجح |
| 865 | legacy events are refused without being treated as bundles | نجح |
| 866 | carried legacy events reach push_bundle and recovery intake as sealed bundles | نجح |
| 867 | a bundle from another device scope is refused | نجح |
| 868 | the licence payload is signed with the gateway P-256 key | نجح |
| 869 | the signing keyring rotates keys and embeds the active key id | نجح |
| 870 | an unknown active signing key id is refused | نجح |
| 871 | owner licences sign with null writer and zero epoch | نجح |
| 872 | writer licences require a writer id and positive epoch | نجح |
| 873 | activation rejects unsupported kinds before any RPC | نجح |
| 874 | activation requires kind and idempotency key | نجح |
| 875 | activation passes kind and idempotency to v2 and maps rejection statuses | نجح |
| 876 | activation success signs a role-aware licence and device token | نجح |
| 877 | licence refresh is role aware and refuses retired writers | نجح |
| 878 | health advertises control, status and recovery capabilities | نجح |
| 879 | device status route is scoped to the token device and role | نجح |
| 880 | recovery intake is writer-only and validates bundles before RPC | نجح |
| 881 | control delta scope reaches pull_delta with the verified branch | نجح |
| 882 | health advertises restore_reconcile_v1 and watermark enforces device scope | نجح |
| 883 | admin writer replace and recovery bundle routes enforce operator auth and inputs | نجح |
| 884 | owner decision inbox and pulse enforce writer vs owner vs admin boundaries | نجح |
| 885 | admin control plane v2 enforces production auth, AAL2 MFA, and 5-role RBAC | نجح |
| 886 | device sync messages, sanitized errors, feature flags, and telemetry reject PII | نجح |
| 887 | branch snapshots are bound to the current writer and scope | نجح |

## فحوص SQL المحلية

جرى تشغيل عبارات التحقق عبر PGlite مع محاكاة دوال التأكيد. يتضمن كل ملف وصف الحالات.

| الملف | عدد التحققات الناجحة |
|---|---:|
| [0001_activation_rls.test.sql](../../supabase/tests/0001_activation_rls.test.sql) | 10 |
| [0002_sync_and_owner.test.sql](../../supabase/tests/0002_sync_and_owner.test.sql) | 40 |
| [0003_subscriptions_admin.test.sql](../../supabase/tests/0003_subscriptions_admin.test.sql) | 18 |
| [0004_activation_hardening.test.sql](../../supabase/tests/0004_activation_hardening.test.sql) | 45 |
| [0005_control_and_recovery.test.sql](../../supabase/tests/0005_control_and_recovery.test.sql) | 48 |
| [0006_writer_replacement_and_recovery.test.sql](../../supabase/tests/0006_writer_replacement_and_recovery.test.sql) | 20 |
| [0007_owner_decisions_and_pulse.test.sql](../../supabase/tests/0007_owner_decisions_and_pulse.test.sql) | 16 |
| [0008_admin_control_plane_v2.test.sql](../../supabase/tests/0008_admin_control_plane_v2.test.sql) | 17 |
| [0009_owner_branch_totals.test.sql](../../supabase/tests/0009_owner_branch_totals.test.sql) | 5 |
