import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/time/business_time_zone.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/debts_aging_report.dart';
import 'package:mini_business_os/features/reports/domain/models/inventory_valuation_report.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';

import '../../support/staff_pin_fixture.dart';

class _Reports implements ReportRepository {
  String? branchId;
  DateTime? date;
  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
    ReportFilter? filter,
  }) async {
    this.branchId = branchId;
    this.date = date;
    return DailyClosingSummary.empty(
      merchantId: merchantId,
      branchId: branchId,
      date: date,
    );
  }

  @override
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async => InventoryValuationReport(
    totalCostValue: Money.zero(),
    totalRetailValue: Money.zero(),
    potentialGrossProfit: Money.zero(),
    totalUniqueProducts: 2,
    lowStockCount: 1,
    outOfStockCount: 1,
    lowStockItems: const [],
  );
  @override
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async => DebtsAgingReport.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  late Branch branch;
  late _Reports reports;
  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Test',
      ownerPin: '7416',
    );
    branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    await getIt<StaffAuthService>().switchActiveUser(
      userId: owner.id,
      pin: '7416',
    );
    reports = _Reports();
    await getIt.unregister<ReportRepository>();
    getIt.registerSingleton<ReportRepository>(reports);
  });
  tearDown(() async => db.close());
  testWidgets('home uses branch reports and displays inventory exceptions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();
    expect(reports.branchId, branch.id);
    expect(
      reports.date,
      BusinessTimeZone.dateAt(DateTime.now(), branch.businessTimeZone),
    );
    expect(find.textContaining('نفد من المخزون'), findsOneWidget);
    expect(find.textContaining('لا توجد استثناءات أو موافقات'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
