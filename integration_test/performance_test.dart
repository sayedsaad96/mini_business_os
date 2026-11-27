import 'dart:io';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/sales/presentation/screens/pos_screen.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/products/data/repositories/product_repository_impl.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_state.dart';

import '../test/support/fixture_checkout_authorization.dart';
import 'performance_fixture.dart';

const _samples = 30;
const _warmups = 3;

Future<Map<String, Object>> _measure(
  Future<void> Function() operation, {
  Future<void> Function()? afterEach,
}) async {
  for (var i = 0; i < _warmups; i++) {
    await operation();
    await afterEach?.call();
  }
  final samples = <int>[];
  for (var i = 0; i < _samples; i++) {
    final watch = Stopwatch()..start();
    await operation();
    samples.add(watch.elapsedMicroseconds);
    await afterEach?.call();
  }
  final sorted = [...samples]..sort();
  return {
    'unit': 'microseconds',
    'samples': samples,
    'median': (sorted[14] + sorted[15]) / 2,
    'p95': sorted[28], // nearest rank, ceil(0.95 * 30)
  };
}

int? _rss() {
  try {
    return ProcessInfo.currentRss;
  } on UnsupportedError {
    return null;
  }
}

class _BenchmarkPosCubit extends PosCubit {
  _BenchmarkPosCubit({
    required super.saleRepository,
    required super.productRepository,
    required super.partyRepository,
  });
  late Future<void> ready;

  @override
  Future<void> init({String? merchantId, String? branchId}) => ready = super
      .init(merchantId: benchmarkMerchant, branchId: benchmarkBranch);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('profile POS and full-period sales report', (tester) async {
    final directory = await Directory.systemTemp.createTemp(
      'mini_os_benchmark_',
    );
    final db = AppDatabase.forTesting(
      NativeDatabase.createInBackground(
        File('${directory.path}${Platform.pathSeparator}benchmark.sqlite'),
      ),
    );
    addTearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });
    await seedPerformanceFixture(db);
    final productRepo = ProductRepositoryImpl(db);
    final partyRepo = PartyRepositoryImpl(db);
    final saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    final reportRepo = ReportRepositoryImpl(db);
    PosCubit makeCubit() => PosCubit(
      saleRepository: saleRepo,
      productRepository: productRepo,
      partyRepository: partyRepo,
    );
    // Seed the default drawer outside the measured startup.
    await partyRepo.seedDefaultPartiesIfEmpty(
      benchmarkMerchant,
      benchmarkBranch,
    );
    late _BenchmarkPosCubit renderedCubit;
    getIt.registerFactory<PosCubit>(
      () => renderedCubit = _BenchmarkPosCubit(
        saleRepository: saleRepo,
        productRepository: productRepo,
        partyRepository: partyRepo,
      ),
    );
    addTearDown(() async => getIt.unregister<PosCubit>());
    final renderedOpen = await _measure(
      () async {
        await tester.pumpWidget(const MaterialApp(home: PosScreen()));
        await tester.runAsync(() => renderedCubit.ready);
        expect(
          renderedCubit.state.status,
          PosStatus.ready,
          reason: renderedCubit.state.errorMessage,
        );
        await tester.pumpAndSettle();
        expect(find.text('Product 0000'), findsOneWidget);
      },
      afterEach: () async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
    await tester.pumpWidget(const MaterialApp(home: PosScreen()));
    await tester.runAsync(() => renderedCubit.ready);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(GridView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      while (renderedCubit.state.loadingProducts) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(renderedCubit.state.products.length, greaterThan(50));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final startup = await _measure(() async {
      final cubit = makeCubit();
      try {
        await cubit.init(
          merchantId: benchmarkMerchant,
          branchId: benchmarkBranch,
        );
        expect(
          cubit.state.status,
          PosStatus.ready,
          reason: cubit.state.errorMessage,
        );
        expect(cubit.state.products.length, 50);
        expect(cubit.state.hasMoreProducts, isTrue);
      } finally {
        await cubit.close();
      }
    });
    final cubit = makeCubit();
    await cubit.init(merchantId: benchmarkMerchant, branchId: benchmarkBranch);
    expect(
      cubit.state.status,
      PosStatus.ready,
      reason: cubit.state.errorMessage,
    );
    final search = await _measure(() async {
      await cubit.search('Product 4321');
      final matches = cubit.state.filteredProducts;
      expect(matches.length, 1);
      expect(matches.single.id, 'product-0-4321');
    });
    await cubit.close();
    Future<void> checkReport(DateTime end, int invoices) async {
      final result = await reportRepo.getSalesReport(
        merchantId: benchmarkMerchant,
        branchId: benchmarkBranch,
        startDate: benchmarkStart,
        endDate: end,
      );
      expect(result.invoicesCount, invoices);
      expect(result.grossSales.minorUnits, invoices * 123);
      expect(result.netSales.minorUnits, invoices * 123);
    }

    final smallerReport = await _measure(
      () => checkReport(DateTime.utc(2024, 3), 10000),
    );
    Object? reportFailure;
    StackTrace? reportStack;
    Map<String, Object> report;
    try {
      report = await _measure(() => checkReport(benchmarkEnd, 50000));
    } catch (error, stack) {
      reportFailure = error;
      reportStack = stack;
      report = {
        'failure': error.toString().split('\n').first,
        'phase': 'warmup_or_measurement',
      };
    }
    Future<List<Map<String, Object?>>> plan(String sql) async =>
        (await db.customSelect('EXPLAIN QUERY PLAN $sql').get())
            .map((row) => row.data)
            .toList();
    binding.reportData = {
      'fixture': {
        'branches': 2,
        'products': 10000,
        'sales': 100000,
        'sale_items': 100000,
      },
      'environment': {
        'platform': Platform.operatingSystem,
        'os_version': Platform.operatingSystemVersion,
        'dart_version': Platform.version,
        'device': const String.fromEnvironment(
          'BENCHMARK_DEVICE',
          defaultValue: 'unspecified',
        ),
        'app_version': const String.fromEnvironment(
          'BENCHMARK_APP_VERSION',
          defaultValue: 'unspecified',
        ),
        'run_label': const String.fromEnvironment(
          'BENCHMARK_RUN_LABEL',
          defaultValue: 'unspecified',
        ),
      },
      'warmups': _warmups,
      'rss_bytes_after_measurements': _rss(),
      'pos_rendered_catalog_open': renderedOpen,
      'pos_cubit_startup': startup,
      'pos_cubit_catalog_search': search,
      'sales_report_smaller_window': smallerReport,
      'sales_report': report,
      'query_plans': {
        'sales_scope': await plan(
          "SELECT * FROM sales WHERE merchant_id = '$benchmarkMerchant' AND branch_id = '$benchmarkBranch' AND created_at >= 1704067200 AND created_at < 1735689600 AND status != 'cancelled'",
        ),
        'sale_items_join': await plan(
          "SELECT sale_items.* FROM sale_items JOIN sales ON sales.id = sale_items.sale_id WHERE sales.merchant_id = '$benchmarkMerchant' AND sales.branch_id = '$benchmarkBranch' AND sales.created_at >= 1704067200 AND sales.created_at < 1735689600",
        ),
        'sale_items_subquery': await plan('''
          SELECT sale_items.* FROM sale_items WHERE sale_id IN (
            SELECT id FROM sales WHERE merchant_id = '$benchmarkMerchant'
              AND branch_id = '$benchmarkBranch' AND created_at >= 1704067200
              AND created_at < 1735689600 AND status != 'cancelled'
          ) ORDER BY sale_items.rowid
        '''),
        'products_scope': await plan(
          "SELECT * FROM products WHERE merchant_id = '$benchmarkMerchant' AND branch_id = '$benchmarkBranch'",
        ),
      },
    };
    if (reportFailure != null) {
      const allowBaselineLimit = bool.fromEnvironment(
        'BENCHMARK_ALLOW_BASELINE_LIMIT',
      );
      final knownLimit = reportFailure.toString().toLowerCase().contains(
        'too many sql variables',
      );
      if (!allowBaselineLimit || !knownLimit) {
        Error.throwWithStackTrace(reportFailure, reportStack!);
      }
    }
  }, timeout: const Timeout(Duration(hours: 2)));
}
