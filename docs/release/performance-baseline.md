# T16 performance baseline

The benchmark creates a disposable SQLite database with two branches, 10,000
products, 100,000 invoices, and 100,000 sale lines. Each operation uses three
warm-up runs and 30 timed runs. The 95th percentile is the 29th sorted sample.
The POS measurements cover controller startup and in-memory search filtering.
The sales reports cover 10,000 and 50,000 invoices from one branch.

## Windows profile

The baseline used commit `1aed920`, Flutter 3.47.9, Dart 3.13.7, and Windows
10 Pro build 26300 on an Intel Core i7-1265U. The optimized run used the same
host and toolchain. Process RSS at the end was 387.1 MiB in the baseline and
255.5 MiB after optimization. The baseline stopped during the full-period
report warm-up, so these RSS readings cover different completed workloads.

| Operation | Baseline median | Baseline p95 | Optimized median | Optimized p95 | p95 ceiling |
| --- | ---: | ---: | ---: | ---: | ---: |
| POS controller startup | 147.601 ms | 155.688 ms | 82.656 ms | 90.733 ms | 160 ms |
| POS search and filtering | 0.3585 ms | 0.458 ms | 0.391 ms | 0.577 ms | 0.600 ms |
| Sales report, 10,000 invoices | 518.447 ms | 550.453 ms | 257.310 ms | 296.468 ms | 400 ms |
| Sales report, 50,000 invoices | SQLite variable limit | | 1,219.596 ms | 1,835.985 ms | 2,000 ms |

The baseline scanned `sales` and `sale_items` in the representative invoice
query plans. Product lookup used `products_catalog_scope`. A separate
regression test reproduced the SQL variable limit on a 100,000-invoice report,
then verified invoice counts, sales, tax, payments, and stock cost after the
fix. The measured query uses `sales_scope_date` for branch and date lookup
and `sale_items_sale` for invoice lines. SQLite sorts the lines by their
stored order to keep the first historical product snapshot consistent.

The first optimization run reached 178.328 ms startup p95. Loading shared units
and categories once and skipping default seeding when the branch already had
its walk-in customer and accounts brought startup within the existing ceiling.

## Reproduction

```sh
flutter pub get --enforce-lockfile
flutter drive --profile --no-dds -d <device-id> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/performance_test.dart \
  --dart-define=BENCHMARK_DEVICE=<device-label> \
  --dart-define=BENCHMARK_APP_VERSION=<revision> \
  --dart-define=BENCHMARK_RUN_LABEL=<run-label>
```

The driver writes `build/performance-benchmark.json` with raw samples, process
RSS, environment details, and query plans. The baseline used
`BENCHMARK_ALLOW_BASELINE_LIMIT=true` to record the SQLite failure while
retaining the other measurements. Leave that flag off for verification runs.

The POS catalog now loads a bounded page, and searches fetch scoped lightweight
SQLite batches before hydrating matching products. The benchmark now measures
controller startup with 50 products and database-backed search for a distant
product; those results are not comparable to the full-catalog controller startup
and in-memory filtering measurements above. It also measures mounting the POS
screen through a ready, settled catalog frame and separately checks scrolling
to a later page. These new series require fresh measurements and ceilings.

## Windows paging run — November 24, 2026

A profile run of the uncommitted working tree on Windows 10 Pro build 26300,
Flutter 3.47.9 and Dart 3.13.7 used the same synthetic fixture, three warm-ups
and 30 samples. Other verification was running concurrently, so repeat these
measurements under controlled load before using them for release decisions. The
[raw samples and query plans](t16-paging-windows.json) include the complete run.

| Operation | Median | p95 | Existing p95 ceiling |
| --- | ---: | ---: | ---: |
| Rendered POS mount to settled catalog | 387.285 ms | 550.051 ms | Not yet set |
| POS controller startup, first 50 products | 24.158 ms | 38.292 ms | Not comparable to full-catalog startup |
| POS database search, distant match | 263.197 ms | 456.991 ms | Not comparable to in-memory filtering |
| Sales report, 10,000 invoices | 629.081 ms | 1,545.538 ms | 400 ms |
| Sales report, 50,000 invoices | 2,089.756 ms | 3,583.372 ms | 2,000 ms |

The rendered measurement includes mounting the real POS screen, loading its
first page, and pumping until the catalog settles; it is not a measurement of
physical display presentation or individual frame build and raster times. The
scroll check loaded a later page. The largest rendered-opening sample was
2,024.862 ms. Both report p95 results exceeded their existing ceilings in this
run and require investigation and controlled remeasurement. Process RSS at the
end was 312.0 MiB. Android reference-device measurements remain pending.

## Windows UI-pass verification run — November 28, 2026

A profile run after the UI modernization pass (design tokens, Cairo font,
Material Symbols icons, shared widgets) on the same host and OS build, now
under an otherwise idle load with the full committed state. Three warm-ups and
30 samples per operation; the [raw samples and query plans](t16-ui-pass-windows.json)
include the complete run. Same fixture and measurement methodology as above.

| Operation | Median | p95 | Existing p95 ceiling | Status |
| --- | ---: | ---: | ---: | --- |
| Rendered POS mount to settled catalog | 250.654 ms | 272.577 ms | Not yet set | ~2× faster than the Nov 24 run |
| POS controller startup, first 50 products | 4.299 ms | 6.384 ms | Not comparable to full-catalog startup | Faster than Nov 24 (38.292 ms p95) |
| POS database search, distant match | 83.644 ms | 107.718 ms | Not comparable to in-memory filtering | Faster than Nov 24 (456.991 ms p95) |
| Sales report, 10,000 invoices | 168.477 ms | 202.188 ms | 400 ms | Within ceiling |
| Sales report, 50,000 invoices | 795.252 ms | 906.243 ms | 2,000 ms | Within ceiling |

Both report p95 ceilings that failed in the November 24 run are now met.
Attribution is mixed: the November 24 run explicitly noted concurrent
verification load, and the committed data-layer work since `9ac00af` also
contributes; this pass's UI changes (bounded low-stock list in the inventory
report, load-once home dashboard instead of per-build SQL, no full
materialization regressions) remove UI-thread jank rather than query time.
Process RSS at the end was 376.7 MiB. Android reference-device measurements
remain pending.

## SQL report aggregation — December 5, 2026

A project audit on commit `95eedfd` (Flutter 3.50.1) again exceeded both
report ceilings (10,000 invoices: 722 ms p95 vs 400 ms; 50,000 invoices:
3.11 s p95 vs 2 s) while the POS catalog opened in 372 ms p95. The sales
report and the profit COGS calculation hydrated every sale line of the
period into Dart objects before aggregating.

The report queries now aggregate in SQL: per-product quantity, revenue and
cost for the sales report (with the estimated-cost fallback expressed in
SQL), per-product return credits, and a single conditional SUM for COGS.
A returns scope index was added to the always-at-open performance indexes.
The 100,000-invoice
exact-totals test and the report repository tests pass unchanged, so the
figures are byte-for-byte the same; only the materialization moved.

These ceilings still need a controlled-load profile remeasurement on the
same fixture before they can be called met again — the audit samples above
are the last profile numbers. Android reference-device measurements remain
pending.
